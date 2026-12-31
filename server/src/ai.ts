import Anthropic from '@anthropic-ai/sdk';
import type { Account } from './account';
import { type Env, FALLBACK_MODELS, LONG_PRICES, PARTS, PRICES, PRO_PARTS, type Settings } from './config';
import type { Fetch } from './google';
import { allowance } from './debt';
import { packSpans, type Span } from './packs';
import { systemPrompt, taskPrompt } from './prompts';
import { AnswerFilter } from './stream';
import { count, dayOf, HttpError } from './util';

/// The AI gateway. The app sends the transcript text, the names of the
/// instructions and the shape of the answer; the server puts in the
/// instructions, chooses the model, holds the key and stops at the limits. Text passes through and is never stored or logged.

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
  /** Which part of the report this is, for the cost per part. */
  part: string;
}

export function parseRequest(b: Record<string, unknown>): AiRequest {
  // The names are for whoever reads this code: the answer does not tell them.
  const bad = (_field: string) => new HttpError(400, 'bad_request');
  const text = (k: string, need = true): string => {
    const v = b[k];
    if (v === undefined && !need) return '';
    if (typeof v !== 'string' || (need && !v.trim())) throw bad(k);
    return v;
  };
  const system = systemPrompt(text('system'));
  const user = text('user');
  const task = taskPrompt(text('task', false));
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
    part: PARTS.has(b.part as string) ? `${b.part}${b.redo === true ? '_redo' : ''}` : 'other',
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
  const long = LONG_PRICES[model];
  const p =
    long && t.input + t.write + t.read > long.over ? long.price : (PRICES[model] ?? [4, 5, 0.2, 20]);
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

/** Adds [micros] to [span], unless it passes what the span allows. */
async function charge(db: D1Database, span: Span, micros: number): Promise<boolean> {
  await open(db, span);
  const r = await db
    .prepare(
      'UPDATE usage SET cost_micros=cost_micros+?1, requests=requests+1 WHERE owner=?2 AND period=?3 AND cost_micros+?1<=?4',
    )
    .bind(micros, span.owner, span.period, span.cost * 1e6)
    .run();
  return r.meta.changes > 0;
}

const open = (db: D1Database, span: Span) =>
  db.prepare('INSERT OR IGNORE INTO usage(owner,period) VALUES(?,?)').bind(span.owner, span.period).run();

const settleOwner = (db: D1Database, span: Span, diff: number) =>
  db
    .prepare('UPDATE usage SET cost_micros=MAX(0,cost_micros+?) WHERE owner=? AND period=?')
    .bind(diff, span.owner, span.period);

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
       AND (SELECT SUM(cost_micros) FROM spend WHERE day=?2 AND pool<>'listen')+?1<=?4
       AND (?3<>'trial' OR cost_micros+?1<=?5)`,
    )
    .bind(micros, day, p, s.daily_cost_usd * 1e6, s.daily_trial_cost_usd * 1e6)
    .run();
  return r.meta.changes > 0;
}

async function takeMinutes(db: D1Database, span: Span, n: number): Promise<boolean> {
  await open(db, span);
  const r = await db
    .prepare(
      // A meeting that starts within the allowance may finish past it.
      'UPDATE usage SET minutes=minutes+?1 WHERE owner=?2 AND period=?3 AND minutes<?4',
    )
    .bind(n, span.owner, span.period, span.minutes)
    .run();
  return r.meta.changes > 0;
}

const giveMinutes = (db: D1Database, span: Span, n: number) =>
  db
    .prepare('UPDATE usage SET minutes=MAX(0,minutes-?) WHERE owner=? AND period=?')
    .bind(n, span.owner, span.period);

interface Held {
  span: Span;
  /** Minutes this request added; 0 when the meeting was counted before. */
  minutes: number;
}

/** Takes what a request needs from the first of [spans] that has it: the
 *  minutes of the meeting, once however often it is analysed, and [micros]
 *  of AI cost. Null when none has enough. */
async function hold(
  db: D1Database,
  now: number,
  a: Account,
  r: AiRequest,
  spans: Span[],
  micros: number,
): Promise<Held | null> {
  let extra = 0;
  let before = 0;
  if (r.meeting) {
    const seen = await db
      .prepare('SELECT minutes FROM meetings WHERE owner=? AND meeting=?')
      .bind(a.owner, r.meeting)
      .first<{ minutes: number }>();
    before = seen?.minutes ?? 0;
    if (r.minutes > before) {
      // The parts of one report arrive together: only the first one to
      // write this row adds the minutes.
      const claim = await db
        .prepare(
          `INSERT INTO meetings(owner,meeting,minutes,day) VALUES(?1,?2,?3,?4)
           ON CONFLICT(owner,meeting) DO UPDATE SET minutes=?3 WHERE minutes=?5`,
        )
        .bind(a.owner, r.meeting, r.minutes, dayOf(now), seen?.minutes ?? -1)
        .run();
      if (claim.meta.changes > 0) extra = r.minutes - before;
    }
  }
  for (const span of spans) {
    if (extra > 0 && !(await takeMinutes(db, span, extra))) continue;
    if (await charge(db, span, micros)) return { span, minutes: extra };
    if (extra > 0) await giveMinutes(db, span, extra).run();
  }
  if (extra === 0) return null;
  await db.batch(uncount(db, a, r, extra));
  // Already paid for up to here: its report is still written.
  if (before > 0) {
    for (const span of spans) if (await charge(db, span, micros)) return { span, minutes: 0 };
  }
  return null;
}

/** The meeting as it was before [n] minutes were added. */
const uncount = (db: D1Database, a: Account, r: AiRequest, n: number) => [
  db
    .prepare('UPDATE meetings SET minutes=minutes-? WHERE owner=? AND meeting=?')
    .bind(n, a.owner, r.meeting!),
  db.prepare('DELETE FROM meetings WHERE owner=? AND meeting=? AND minutes<=0').bind(a.owner, r.meeting!),
];

async function undoMinutes(db: D1Database, a: Account, r: AiRequest, h: Held): Promise<void> {
  if (h.minutes <= 0) return;
  await db.batch([giveMinutes(db, h.span, h.minutes), ...uncount(db, a, r, h.minutes)]);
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
  if (a.plan === 'free') {
    await count(db, now, 'quota_reached', 'free').run();
    throw new HttpError(402, 'subscription_required');
  }
  if (a.plan === 'plus' && PRO_PARTS.has(body.part as string)) {
    throw new HttpError(402, 'premium_required');
  }
  if (!s.ai_enabled || (a.trial && !s.ai_trial_enabled)) throw new HttpError(503, 'ai_paused');
  const { minutes, cost } = await allowance(db, s, a);
  const who = pool(a);
  const day = dayOf(now);
  const light = s.report_mix || (s.report_translate && r.part === 'second_language');
  const model = a.plan === 'plus' ? s.model_mix : !r.fast ? s.model_report : light ? s.model_mix : s.model_fast;

  const held = Math.ceil(estimate(model, r));
  const spans = [{ owner: a.owner, period: a.period, minutes, cost }, ...(await packSpans(db, now, a))];
  const from = await hold(db, now, a, r, spans, held);
  if (!from) {
    await count(db, now, 'quota_reached', who).run();
    throw new HttpError(402, 'quota_reached', { plan: who });
  }
  if (!(await chargeDay(db, day, who, held, s))) {
    await undoMinutes(db, a, r, from);
    await settleOwner(db, from.span, -held).run();
    await count(db, now, 'daily_cap_hit', who).run();
    // The app is told no more than that AI is paused.
    throw new HttpError(503, 'ai_paused');
  }
  const settle = async (micros: number, outcome: string, used?: Tokens) => {
    await db.batch([
      settleOwner(db, from.span, micros - held),
      settleDay(db, day, who, micros - held),
      count(db, now, 'ai_requests', outcome),
      count(db, now, 'ai_cost_micros', model, micros),
      count(db, now, 'ai_minutes', from.span.pack ? 'pack' : who, from.minutes),
      // Shows whether the parts of a report share the transcript.
      count(db, now, 'ai_tokens', 'cache_read', used?.read ?? 0),
      count(db, now, 'ai_tokens', 'cache_write', used?.write ?? 0),
      // What each part really costs with each model, and how often a part
      // had to be written again (<part>_redo against <part>).
      ...Object.entries({ n: 1, cost_micros: micros, ...used }).map(([k, n]) =>
        count(db, now, 'ai_part', `${r.part}.${model}.${k}`, n),
      ),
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
    await undoMinutes(db, a, r, from);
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
  const answer = new AnswerFilter();
  waitUntil(
    (async () => {
      let outcome = 'ok';
      try {
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          usage.push(value);
          await writer.write(answer.push(value));
          if (answer.leaked) {
            outcome = 'withheld';
            await reader.cancel().catch(() => {});
            break;
          }
        }
        await writer.close();
        if (!usage.done && !answer.leaked) outcome = 'cut';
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
