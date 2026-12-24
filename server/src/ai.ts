import Anthropic from '@anthropic-ai/sdk';
import { type Account, limits } from './account';
import { type Env, FALLBACK_MODELS, PRICES, type Settings } from './config';
import type { Fetch } from './google';
import { count, dayOf, HttpError } from './util';

/// The AI gateway. The app sends the transcript text and the shape of the
/// answer; the server chooses the model, holds the key and stops at the
/// limits. Text passes through and is never stored or logged.

const MAX_CHARS = 1_500_000;
const EFFORTS = { quick: 'low', deep: 'medium', expert: 'high' } as const;
const MAX_TOKENS = 64_000;

export interface AiRequest {
  system: string;
  user: string;
  task?: string;
  /** Left out when the shape is told in words: a different schema in each
   *  part of a report would make each pay for the transcript again. */
  schema?: Record<string, unknown>;
  /** Whether other requests will send the same text again. */
  cache: boolean;
  effort: 'low' | 'medium' | 'high';
  fast: boolean;
  maxTokens: number;
  /** Random id of the meeting, for counting each one once. */
  meeting?: string;
  minutes: number;
}

export function parseRequest(b: Record<string, unknown>): AiRequest {
  const bad = (what: string) => new HttpError(400, 'bad_request', { field: what });
  const text = (k: string, need = true): string => {
    const v = b[k];
    if (v === undefined && !need) return '';
    if (typeof v !== 'string' || (need && !v.trim())) throw bad(k);
    return v;
  };
  const system = text('system');
  const user = text('user');
  const task = text('task', false);
  if (system.length + user.length + task.length > MAX_CHARS) throw new HttpError(413, 'too_large');
  if (b.schema !== undefined && (!b.schema || typeof b.schema !== 'object' || Array.isArray(b.schema))) {
    throw bad('schema');
  }
  const effort = EFFORTS[(b.mode ?? 'deep') as keyof typeof EFFORTS];
  if (!effort) throw bad('mode');
  const maxTokens = Number(b.max_tokens ?? 16000);
  if (!Number.isInteger(maxTokens) || maxTokens < 1) throw bad('max_tokens');
  const meeting = text('meeting', false);
  if (meeting && !/^[0-9a-f]{16,64}$/.test(meeting)) throw bad('meeting');
  const claimed = Number(b.minutes ?? 0);
  if (!Number.isFinite(claimed) || claimed < 0 || claimed > 1440) throw bad('minutes');
  return {
    system,
    user,
    task: task || undefined,
    schema: b.schema as Record<string, unknown> | undefined,
    cache: b.cache !== false,
    effort,
    fast: b.fast === true,
    maxTokens: Math.min(maxTokens, MAX_TOKENS),
    meeting: meeting || undefined,
    // Nobody speaks more than about 2,000 characters a minute, so a long
    // transcript is not accepted as a short meeting.
    minutes: meeting ? Math.max(1, Math.ceil(claimed), Math.ceil(user.length / 2000)) : 0,
  };
}

interface Tokens {
  input: number;
  write: number;
  read: number;
  output: number;
}

/** Cost in millionths of a dollar (price per million = micros per token). */
export function costMicros(model: string, t: Tokens): number {
  // A model that is not in the list is counted at the highest price.
  const p = PRICES[model] ?? [4, 5, 0.2, 20];
  return Math.ceil(t.input * p[0] + t.write * p[1] + t.read * p[2] + t.output * p[3]);
}

/** What a request will probably cost, held back until the real cost is
 *  known, so many requests at once cannot run past a limit. */
export function estimate(model: string, r: AiRequest): number {
  const chars = r.system.length + r.user.length + (r.task?.length ?? 0);
  const read = chars / 3;
  return costMicros(model, {
    input: r.cache ? 0 : read,
    write: r.cache ? read : 0,
    read: 0,
    output: r.maxTokens / 8,
  });
}

const pool = (a: Account) => (a.trial ? 'trial' : 'pro');

/** Adds [micros] for the customer, unless it passes [cap]. */
async function charge(db: D1Database, a: Account, micros: number, cap: number): Promise<boolean> {
  await db
    .prepare('INSERT OR IGNORE INTO usage(owner,period) VALUES(?,?)')
    .bind(a.owner, a.period)
    .run();
  const r = await db
    .prepare(
      'UPDATE usage SET cost_micros=cost_micros+?1, requests=requests+1 WHERE owner=?2 AND period=?3 AND cost_micros+?1<=?4',
    )
    .bind(micros, a.owner, a.period, cap)
    .run();
  return r.meta.changes > 0;
}

const settleOwner = (db: D1Database, a: Account, diff: number) =>
  db
    .prepare('UPDATE usage SET cost_micros=MAX(0,cost_micros+?) WHERE owner=? AND period=?')
    .bind(diff, a.owner, a.period);

const settleDay = (db: D1Database, day: string, p: string, diff: number) =>
  db.prepare('UPDATE spend SET cost_micros=MAX(0,cost_micros+?) WHERE day=? AND pool=?').bind(diff, day, p);

async function chargeDay(
  db: D1Database,
  day: string,
  p: string,
  micros: number,
  s: Settings,
): Promise<boolean> {
  await db.prepare('INSERT OR IGNORE INTO spend(day,pool) VALUES(?,?)').bind(day, p).run();
  const r = await db
    .prepare(
      `UPDATE spend SET cost_micros=cost_micros+?1 WHERE day=?2 AND pool=?3
       AND (SELECT SUM(cost_micros) FROM spend WHERE day=?2)+?1<=?4
       AND (?3<>'trial' OR cost_micros+?1<=?5)`,
    )
    .bind(micros, day, p, s.daily_cost_usd * 1e6, s.daily_trial_cost_usd * 1e6)
    .run();
  return r.meta.changes > 0;
}

/** Counts a meeting's minutes once, however often it is analysed. Returns
 *  what was added, or -1 when the minutes left do not cover it. */
async function countMinutes(
  db: D1Database,
  now: number,
  a: Account,
  r: AiRequest,
  limit: number,
): Promise<number> {
  if (!r.meeting) return 0;
  const seen = await db
    .prepare('SELECT minutes FROM meetings WHERE owner=? AND meeting=?')
    .bind(a.owner, r.meeting)
    .first<{ minutes: number }>();
  const extra = r.minutes - (seen?.minutes ?? 0);
  if (extra <= 0) return 0;
  await db
    .prepare('INSERT OR IGNORE INTO usage(owner,period) VALUES(?,?)')
    .bind(a.owner, a.period)
    .run();
  // The parts of one report arrive together: only the first one to write
  // this row adds the minutes.
  const claim = await db
    .prepare(
      `INSERT INTO meetings(owner,meeting,minutes,day) VALUES(?1,?2,?3,?4)
       ON CONFLICT(owner,meeting) DO UPDATE SET minutes=?3 WHERE minutes=?5`,
    )
    .bind(a.owner, r.meeting, r.minutes, dayOf(now), seen?.minutes ?? -1)
    .run();
  if (claim.meta.changes === 0) return 0;
  const ok = await db
    .prepare(
      // A meeting that starts within the allowance may finish past it.
      'UPDATE usage SET minutes=minutes+?1 WHERE owner=?2 AND period=?3 AND minutes<?4',
    )
    .bind(extra, a.owner, a.period, limit)
    .run();
  if (ok.meta.changes > 0) return extra;
  if (seen) {
    await db
      .prepare('UPDATE meetings SET minutes=? WHERE owner=? AND meeting=?')
      .bind(seen.minutes, a.owner, r.meeting)
      .run();
    // Already paid for up to here: its report is still written.
    return 0;
  }
  await db.prepare('DELETE FROM meetings WHERE owner=? AND meeting=?').bind(a.owner, r.meeting).run();
  return -1;
}

async function undoMinutes(db: D1Database, a: Account, r: AiRequest, added: number): Promise<void> {
  if (added <= 0) return;
  await db.batch([
    db
      .prepare('UPDATE usage SET minutes=MAX(0,minutes-?) WHERE owner=? AND period=?')
      .bind(added, a.owner, a.period),
    db
      .prepare('UPDATE meetings SET minutes=minutes-? WHERE owner=? AND meeting=?')
      .bind(added, a.owner, r.meeting!),
    db
      .prepare('DELETE FROM meetings WHERE owner=? AND meeting=? AND minutes<=0')
      .bind(a.owner, r.meeting!),
  ]);
}

/** Reads token counts out of the event stream as it passes by. */
export class UsageReader {
  private buf = '';
  private decoder = new TextDecoder();
  private outChars = 0;
  tokens: Tokens = { input: 0, write: 0, read: 0, output: 0 };
  done = false;

  push(chunk: Uint8Array): void {
    this.buf += this.decoder.decode(chunk, { stream: true });
    let i: number;
    while ((i = this.buf.indexOf('\n')) >= 0) {
      const line = this.buf.slice(0, i).trim();
      this.buf = this.buf.slice(i + 1);
      if (!line.startsWith('data:')) continue;
      this.outChars += line.length;
      try {
        this.event(JSON.parse(line.slice(5)));
      } catch {
        // A line that is not JSON carries no usage.
      }
    }
  }

  private event(e: {
    type?: string;
    message?: { usage?: Record<string, number> };
    usage?: Record<string, number>;
  }): void {
    const u = e.type === 'message_start' ? e.message?.usage : e.usage;
    if (e.type === 'message_stop') this.done = true;
    if (!u) return;
    const t = this.tokens;
    t.input = u.input_tokens ?? t.input;
    t.write = u.cache_creation_input_tokens ?? t.write;
    t.read = u.cache_read_input_tokens ?? t.read;
    t.output = u.output_tokens ?? t.output;
  }

  /** A stream that broke off never told its output: guess on the high side. */
  final(): Tokens {
    if (this.done) return this.tokens;
    return { ...this.tokens, output: Math.max(this.tokens.output, Math.ceil(this.outChars / 3)) };
  }
}

export async function handleAi(
  env: Env,
  http: Fetch,
  s: Settings,
  now: number,
  a: Account,
  body: Record<string, unknown>,
  waitUntil: (p: Promise<unknown>) => void,
): Promise<Response> {
  const r = parseRequest(body);
  if (!env.ANTHROPIC_API_KEY) throw new HttpError(503, 'ai_not_configured');
  const db = env.DB;
  if (a.plan !== 'pro') {
    await count(db, now, 'quota_reached', 'free').run();
    throw new HttpError(402, 'subscription_required');
  }
  if (!s.ai_enabled || (a.trial && !s.ai_trial_enabled)) throw new HttpError(503, 'ai_paused');
  const limit = limits(s, a);
  const who = pool(a);
  const day = dayOf(now);
  const model = r.fast ? s.model_fast : s.model_report;

  const added = await countMinutes(db, now, a, r, limit.minutes);
  if (added < 0) {
    await count(db, now, 'quota_reached', who).run();
    throw new HttpError(402, 'quota_reached', { plan: who });
  }
  const held = Math.ceil(estimate(model, r));
  if (!(await charge(db, a, held, limit.cost * 1e6))) {
    await undoMinutes(db, a, r, added);
    await count(db, now, 'quota_reached', who).run();
    throw new HttpError(402, 'quota_reached', { plan: who });
  }
  if (!(await chargeDay(db, day, who, held, s))) {
    await undoMinutes(db, a, r, added);
    await settleOwner(db, a, -held).run();
    await count(db, now, 'daily_cap_hit', who).run();
    throw new HttpError(503, 'daily_cap');
  }
  const settle = async (micros: number, outcome: string, used?: Tokens) => {
    await db.batch([
      settleOwner(db, a, micros - held),
      settleDay(db, day, who, micros - held),
      count(db, now, 'ai_requests', outcome),
      count(db, now, 'ai_cost_micros', model, micros),
      count(db, now, 'ai_minutes', who, added),
      // Shows whether the parts of a report share the transcript.
      count(db, now, 'ai_tokens', 'cache_read', used?.read ?? 0),
      count(db, now, 'ai_tokens', 'cache_write', used?.write ?? 0),
    ]);
  };

  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, fetch: http, maxRetries: 1 });
  const fallback = FALLBACK_MODELS.has(model);
  let upstream: Response;
  try {
    upstream = await client.beta.messages
      .create({
        model,
        max_tokens: r.maxTokens,
        stream: true,
        system: r.system,
        output_config: {
          effort: r.effort,
          ...(r.schema ? { format: { type: 'json_schema' as const, schema: r.schema } } : {}),
        },
        messages: [
          {
            role: 'user',
            content: [
              // Cached, so the other parts of the same report read the
              // transcript at a fraction of the price.
              {
                type: 'text',
                text: r.user,
                ...(r.cache ? { cache_control: { type: 'ephemeral' as const } } : {}),
              },
              ...(r.task ? [{ type: 'text' as const, text: r.task }] : []),
            ],
          },
        ],
        ...(fallback
          ? { betas: ['server-side-fallback-2026-07-01' as const], fallbacks: 'default' as const }
          : {}),
      })
      .asResponse();
  } catch (e) {
    await undoMinutes(db, a, r, added);
    await settle(0, 'error');
    if (e instanceof Anthropic.APIError) {
      const status = e.status ?? 0;
      // Status and type only: the message can quote the request.
      console.error('ai upstream', status, e.type ?? '');
      if (status === 429 || status === 529 || status >= 500 || status === 0) {
        throw new HttpError(503, 'ai_busy');
      }
      throw new HttpError(502, 'ai_rejected');
    }
    throw e;
  }

  const reader = upstream.body!.getReader();
  const usage = new UsageReader();
  const { readable, writable } = new TransformStream<Uint8Array, Uint8Array>();
  const writer = writable.getWriter();
  waitUntil(
    (async () => {
      let outcome = 'ok';
      try {
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          usage.push(value);
          await writer.write(value);
        }
        await writer.close();
        if (!usage.done) outcome = 'cut';
      } catch {
        // The app went away or the line to the AI broke.
        outcome = 'cut';
        await reader.cancel().catch(() => {});
        await writer.abort().catch(() => {});
      }
      const used = usage.final();
      await settle(costMicros(model, used), outcome, used);
    })(),
  );
  return new Response(readable, {
    headers: { 'content-type': 'text/event-stream', 'cache-control': 'no-store' },
  });
}
