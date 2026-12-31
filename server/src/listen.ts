import type { Account } from './account';
import { type Env, LISTEN_PRICES, type Plan, type Settings, translatesOnline } from './config';
import { allowance, owe } from './debt';
import type { Fetch } from './google';
import { packSpans, type Span } from './packs';
import { allow, count, dayOf, HttpError, monthOf, randomHex } from './util';

/// Online transcription and translation. The sound goes from the app straight
/// to Soniox; this server never gets it. It holds the real key and gives the
/// app a key for one connection of limited length, which Soniox closes by
/// itself. Every minute of a meeting is counted once, together with the
/// report (table meetings).

const DAY = 86_400_000;
/** The app tells how far it is every few minutes; one silent for this long
 *  is no longer counted as open. */
const SILENT = 12 * 60_000;
/** Connections one install may have at the same time: the meeting, and a part
 *  of an earlier one heard again. */
const MAX_OPEN = 2;
/** How far back the speech service's log is read. */
const LOG_BACK = 50 * 3_600_000;
/** Failed tries to hear a part again before it is refused. */
const MAX_TRIES = 5;

const REGIONS = new Set(['eu', 'jp', 'in']);

function host(env: Env, name: 'api' | 'stt-rt'): string {
  const r = env.SONIOX_REGION ?? '';
  if (r && !REGIONS.has(r)) throw new HttpError(503, 'listen_not_configured');
  return `${name}.${r ? `${r}.` : ''}soniox.com`;
}

interface Row {
  id: string;
  owner: string;
  meeting: string;
  plan: Plan;
  trial: number;
  opened_at: number;
  granted: number;
  translated: number;
  heard: number;
  again: number;
}

/** The subscription a meeting belongs to, also just after it ended. */
const ownerOf = (a: Account): string => (a.purchase ? `p:${a.purchase.id}` : a.owner);

/** [a] with the plan the meeting began with. */
function asBegan(a: Account, plan: Plan, trial: boolean, now: number): Account {
  return { ...a, owner: ownerOf(a), plan, trial, period: trial ? 'trial' : monthOf(now) };
}

const spansOf = async (db: D1Database, s: Settings, now: number, a: Account): Promise<Span[]> => [
  { owner: a.owner, period: a.period, ...(await allowance(db, s, a)) },
  ...(await packSpans(db, now, a)),
];

const usedOf = async (db: D1Database, span: Span): Promise<number> =>
  (
    await db
      .prepare('SELECT minutes FROM usage WHERE owner=? AND period=?')
      .bind(span.owner, span.period)
      .first<{ minutes: number }>()
  )?.minutes ?? 0;

/** Minutes left, and how many a meeting already went past the end. */
async function leftOf(db: D1Database, spans: Span[]): Promise<{ left: number; over: number }> {
  let left = 0;
  let over = 0;
  for (const span of spans) {
    const free = span.minutes - (await usedOf(db, span));
    if (free > 0) left += free;
    else if (!span.pack) over = -free;
  }
  return { left, over };
}

/** Counts [seconds] of [meeting], only what is new since the last time. A
 *  meeting that began within the allowance may pass it by a set number of
 *  minutes, taken off the next period (debt.ts); what the device hears after
 *  that is not counted. */
async function countMeeting(
  db: D1Database,
  s: Settings,
  now: number,
  a: Account,
  meeting: string,
  seconds: number,
): Promise<void> {
  const minutes = Math.ceil(seconds / 60);
  if (minutes <= 0) return;
  const before =
    (
      await db
        .prepare('SELECT minutes FROM meetings WHERE owner=? AND meeting=?')
        .bind(a.owner, meeting)
        .first<{ minutes: number }>()
    )?.minutes ?? 0;
  if (minutes <= before) return;
  const claim = await db
    .prepare(
      `INSERT INTO meetings(owner,meeting,minutes,day) VALUES(?1,?2,?3,?4)
       ON CONFLICT(owner,meeting) DO UPDATE SET minutes=?3 WHERE minutes=?5`,
    )
    .bind(a.owner, meeting, minutes, dayOf(now), before)
    .run();
  if (claim.meta.changes === 0) return; // Counted by another request just now.
  let rest = minutes - before;
  const spans = await spansOf(db, s, now, a);
  const add = async (span: Span, n: number, most: number) => {
    await db.prepare('INSERT OR IGNORE INTO usage(owner,period) VALUES(?,?)').bind(span.owner, span.period).run();
    await db
      .prepare('UPDATE usage SET minutes=MAX(minutes,MIN(minutes+?,?)) WHERE owner=? AND period=?')
      .bind(n, most, span.owner, span.period)
      .run();
    await count(db, now, 'listen_minutes', span.pack ? 'pack' : a.trial ? 'trial' : a.plan, n).run();
  };
  for (const span of spans) {
    const n = Math.min(rest, span.minutes - (await usedOf(db, span)));
    if (n <= 0) continue;
    await add(span, n, span.minutes);
    rest -= n;
    if (rest <= 0) return;
  }
  const month = spans[0]!;
  const most = month.minutes + s.listen_over_minutes;
  const n = Math.min(rest, most - (await usedOf(db, month)));
  if (n <= 0) return;
  await add(month, n, most);
  await owe(db, a, n).run();
}

const number = (v: unknown, name: string, max: number): number => {
  const n = Number(v ?? 0);
  if (!Number.isFinite(n) || n < 0 || n > max) throw new HttpError(400, 'bad_request', { field: name });
  return n;
};

/** Seconds of connections that may have been used beyond what the app told:
 *  the app is on the customer's phone, so its word is not proof. */
async function unproven(db: D1Database, owner: string, now: number): Promise<number> {
  const r = await db
    .prepare(
      `SELECT COALESCE(SUM(MAX(0,MIN(granted,(?2-opened_at)/1000)-heard)),0) AS n
       FROM listens WHERE owner=?1 AND settled=0 AND opened_at>?3`,
    )
    .bind(owner, now, now - LOG_BACK)
    .first<{ n: number }>();
  return r?.n ?? 0;
}

/** Cost of what is open now and not told yet, in millionths of a dollar. */
async function openCost(db: D1Database, now: number, trialOnly: boolean): Promise<number> {
  const { results } = await db
    .prepare(
      `SELECT translated, SUM(granted-heard) AS n FROM listens
       WHERE closed=0 AND opened_at>?1 AND opened_at+granted*1000>?2 AND trial>=?3 GROUP BY translated`,
    )
    .bind(now - DAY, now, trialOnly ? 1 : 0)
    .all<{ translated: number; n: number }>();
  return results.reduce((sum, r) => sum + r.n * priceOf(r.translated === 1), 0);
}

async function trialCost(db: D1Database, now: number): Promise<number> {
  const { results } = await db
    .prepare('SELECT translated, SUM(heard) AS n FROM listens WHERE day=? AND trial=1 GROUP BY translated')
    .bind(dayOf(now))
    .all<{ translated: number; n: number }>();
  return results.reduce((sum, r) => sum + r.n * priceOf(r.translated === 1), await openCost(db, now, true));
}

async function dayCost(db: D1Database, day: string): Promise<number> {
  const r = await db
    .prepare("SELECT cost_micros AS n FROM spend WHERE day=? AND pool='listen'")
    .bind(day)
    .first<{ n: number }>();
  return r?.n ?? 0;
}

/** A key for one connection. Body: meeting; seconds (its length so far);
 *  translate (only done where the plan has it, the answer says so); again: {from, to} to hear one part after the meeting. */
export async function openListen(
  env: Env,
  http: Fetch,
  s: Settings,
  now: number,
  a: Account,
  b: Record<string, unknown>,
) {
  const db = env.DB;
  const meeting = b.meeting;
  if (typeof meeting !== 'string' || !/^[0-9a-f]{16,64}$/.test(meeting)) {
    throw new HttpError(400, 'bad_request', { field: 'meeting' });
  }
  const seconds = number(b.seconds, 'seconds', DAY / 1000);
  const owner = ownerOf(a);
  const first = await db
    .prepare('SELECT plan, trial, opened_at FROM listens WHERE owner=? AND meeting=? AND again=0 ORDER BY opened_at LIMIT 1')
    .bind(owner, meeting)
    .first<{ plan: Plan; trial: number; opened_at: number }>();
  const running = first !== null && first.opened_at > now - DAY;
  const again = b.again as { from?: unknown; to?: unknown } | undefined;

  if (a.plan === 'free' && (again || !running)) {
    await count(db, now, 'quota_reached', 'free').run();
    throw new HttpError(402, 'subscription_required');
  }
  if (!env.SONIOX_API_KEY) throw new HttpError(503, 'listen_not_configured');
  if (!s.listen_enabled) throw new HttpError(503, 'listen_paused');
  if (
    (await dayCost(db, dayOf(now))) + (await openCost(db, now, false)) >= s.daily_listen_cost_usd * 1e6 ||
    (a.trial && (await trialCost(db, now)) >= s.daily_trial_listen_cost_usd * 1e6)
  ) {
    await count(db, now, 'daily_cap_hit', 'listen').run();
    throw new HttpError(503, 'daily_cap');
  }

  // One install at a time. One that stopped without a word (switched off, no
  // network) gives way after a while.
  const other = await db
    .prepare(
      `SELECT 1 FROM listens WHERE owner=? AND closed=0 AND device<>? AND last_at>? AND opened_at+granted*1000>? LIMIT 1`,
    )
    .bind(owner, a.device, now - SILENT, now)
    .first();
  if (other) {
    await count(db, now, 'listen_other_device').run();
    throw new HttpError(409, 'other_device');
  }
  const doubt = Math.min(s.listen_unproven_minutes, a.trial ? s.trial_minutes : Infinity) * 60;
  if ((await unproven(db, owner, now)) >= doubt) {
    // Short meetings and a bad network add up too: the log tells.
    if (await allow(db, now, `log:${Math.floor(now / 3.6e6)}:${owner}`, 4)) {
      try {
        await settleListens(env, http, s, now);
      } catch (e) {
        console.error('listens', e instanceof Error ? e.message : 'error');
      }
    }
    if ((await unproven(db, owner, now)) >= doubt) {
      await count(db, now, 'listen_unproven').run();
      throw new HttpError(429, 'slow_down');
    }
  }

  const who = running && !again ? asBegan(a, first.plan, first.trial === 1, now) : a;
  const translated = b.translate === true && translatesOnline(who.plan);
  let granted: number;
  let part: { from: number; to: number } | null = null;
  if (again) {
    part = { from: number(again.from, 'from', DAY / 1000), to: number(again.to, 'to', DAY / 1000) };
    if (part.to <= part.from || !first) throw new HttpError(400, 'bad_request', { field: 'again' });
    await countMeeting(db, s, now, who, meeting, seconds);
    const counted = await db
      .prepare('SELECT minutes FROM meetings WHERE owner=? AND meeting=?')
      .bind(owner, meeting)
      .first<{ minutes: number }>();
    if (part.to > (counted?.minutes ?? 0) * 60 + 60) throw new HttpError(400, 'bad_request', { field: 'to' });
    const { done, tries } = (await db
      .prepare(
        `SELECT COALESCE(SUM(used),0) AS done, COUNT(*) AS tries FROM listens
         WHERE owner=? AND meeting=? AND again=1 AND part_from<? AND part_to>?`,
      )
      .bind(owner, meeting, part.to - 1, part.from + 1)
      .first<{ done: number; tries: number }>())!;
    if (done >= s.listen_again_times || tries >= MAX_TRIES * s.listen_again_times) {
      throw new HttpError(409, 'heard_again_before');
    }
    granted = Math.ceil(part.to - part.from) + 180;
  } else {
    await countMeeting(db, s, now, who, meeting, seconds);
    const { left, over } = await leftOf(db, await spansOf(db, s, now, who));
    const room = left + s.listen_over_minutes - over;
    if (room <= 0 || (left <= 0 && !running)) {
      await count(db, now, 'quota_reached', who.trial ? 'trial' : who.plan).run();
      throw new HttpError(402, 'quota_reached', { plan: who.plan });
    }
    granted = Math.min(room, s.listen_session_minutes) * 60;
    // This connection takes the place of the one before: a phone records one
    // meeting at a time.
    await db.prepare('UPDATE listens SET closed=1 WHERE owner=? AND again=0').bind(owner).run();
  }
  const open = await db
    .prepare('SELECT COUNT(*) AS n FROM listens WHERE owner=? AND closed=0 AND last_at>?')
    .bind(owner, now - SILENT)
    .first<{ n: number }>();
  if ((open?.n ?? 0) >= MAX_OPEN) throw new HttpError(429, 'too_many_open');

  const id = randomHex(16);
  const key = await temporaryKey(env, http, id, granted);
  await db.batch([
    db
      .prepare(
        `INSERT INTO listens(id,owner,meeting,plan,trial,opened_at,last_at,day,granted,translated,again,part_from,part_to,device)
         VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      )
      .bind(
        id,
        owner,
        meeting,
        who.plan,
        who.trial ? 1 : 0,
        now,
        now,
        dayOf(now),
        granted,
        translated ? 1 : 0,
        part ? 1 : 0,
        part?.from ?? null,
        part?.to ?? null,
        a.device,
      ),
    count(db, now, 'listen_opened', part ? 'again' : who.plan),
  ]);
  return { id, key, host: host(env, 'stt-rt'), max_seconds: granted, translate: translated };
}

async function temporaryKey(env: Env, http: Fetch, id: string, seconds: number): Promise<string> {
  let status = 0;
  try {
    const r = await http(`https://${host(env, 'api')}/v1/auth/temporary-api-key`, {
      method: 'POST',
      headers: { authorization: `Bearer ${env.SONIOX_API_KEY}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        usage_type: 'transcribe_websocket',
        expires_in_seconds: 60,
        single_use: true,
        max_session_duration_seconds: Math.min(seconds, 18_000),
        // Says nothing about the customer; the nightly check finds the
        // connection by it.
        client_reference_id: id,
      }),
      signal: AbortSignal.timeout(10_000),
    });
    status = r.status;
    if (r.ok) {
      const { api_key } = (await r.json()) as { api_key?: string };
      if (api_key) return api_key;
    }
  } catch (e) {
    if (e instanceof HttpError) throw e;
  }
  console.error('no speech key', status);
  throw new HttpError(503, 'listen_unavailable');
}

/** How far a connection is. Body: id; heard (seconds this connection has been
 *  open); seconds (length of the meeting so far); done; ok (a part heard
 *  again was kept). */
export async function tickListen(env: Env, s: Settings, now: number, a: Account, b: Record<string, unknown>) {
  const db = env.DB;
  if (typeof b.id !== 'string') throw new HttpError(400, 'bad_request', { field: 'id' });
  const seconds = number(b.seconds, 'seconds', DAY / 1000);
  const row = await db
    .prepare('SELECT * FROM listens WHERE id=? AND owner=?')
    .bind(b.id, ownerOf(a))
    .first<Row>();
  if (!row) throw new HttpError(404, 'not_found');
  const heard = Math.max(row.heard, Math.min(number(b.heard, 'heard', DAY / 1000), row.granted));
  const micros = Math.round((heard - row.heard) * priceOf(row.translated === 1));
  const day = dayOf(now);
  await db.batch([
    db
      .prepare('UPDATE listens SET heard=MAX(heard,?), last_at=?, closed=MAX(closed,?), used=MAX(used,?) WHERE id=?')
      .bind(heard, now, b.done === true ? 1 : 0, row.again && b.ok === true ? 1 : 0, row.id),
    db.prepare("INSERT OR IGNORE INTO spend(day,pool) VALUES(?,'listen')").bind(day),
    db.prepare("UPDATE spend SET cost_micros=cost_micros+? WHERE day=? AND pool='listen'").bind(micros, day),
  ]);
  const who = asBegan(a, row.plan, row.trial === 1, now);
  if (!row.again) await countMeeting(db, s, now, who, row.meeting, seconds);
  const { left, over } = await leftOf(db, await spansOf(db, s, now, who));
  return { left, over };
}

/** Millionths of a dollar per second. */
const priceOf = (translated: boolean): number =>
  ((translated ? LISTEN_PRICES.translated : LISTEN_PRICES.plain) * 1e6) / 3600;

interface Log {
  client_reference_id?: string | null;
  input_audio_duration_ms?: number;
  cost_usd?: string;
}

/** Once a night, and when a customer has much that is not proven: takes the
 *  real lengths from the service's own log. A meeting
 *  the app reported much too short is counted by them. */
export async function settleListens(env: Env, http: Fetch, s: Settings, now: number): Promise<void> {
  if (!env.SONIOX_API_KEY) return;
  const db = env.DB;
  const iso = (ms: number) => `${new Date(ms).toISOString().slice(0, 19)}Z`;
  const touched = new Set<string>();
  let cost = 0;
  let cursor = '';
  for (let page = 0; page < 20; page++) {
    const q = new URLSearchParams({ start_time: iso(now - LOG_BACK), end_time: iso(now), limit: '1000' });
    if (cursor) q.set('cursor', cursor);
    const r = await http(`https://${host(env, 'api')}/v1/usage-logs?${q}`, {
      headers: { authorization: `Bearer ${env.SONIOX_API_KEY}` },
      signal: AbortSignal.timeout(20_000),
    });
    if (!r.ok) throw new Error(`usage log ${r.status}`);
    const j = (await r.json()) as { usage_logs?: Log[]; next_page_cursor?: string | null };
    for (const l of j.usage_logs ?? []) {
      if (!/^[0-9a-f]{32}$/.test(l.client_reference_id ?? '')) continue;
      const was = await db
        .prepare('SELECT heard, translated, day FROM listens WHERE id=? AND settled=0')
        .bind(l.client_reference_id)
        .first<{ heard: number; translated: number; day: string }>();
      if (!was) continue;
      const heard = Math.round((l.input_audio_duration_ms ?? 0) / 1000);
      // A part that was sent whole counts as heard again, whatever the app said.
      const u = await db
        .prepare(
          `UPDATE listens SET heard=?1, closed=1, settled=1,
             used=MAX(used, again=1 AND ?1>=(part_to-part_from)*0.95)
           WHERE id=?2 AND settled=0 RETURNING owner, meeting, again`,
        )
        .bind(heard, l.client_reference_id)
        .first<{ owner: string; meeting: string; again: number }>();
      if (!u) continue;
      const more = Math.round((heard - was.heard) * priceOf(was.translated === 1));
      if (more > 0) {
        await db.batch([
          db.prepare("INSERT OR IGNORE INTO spend(day,pool) VALUES(?,'listen')").bind(was.day),
          db.prepare("UPDATE spend SET cost_micros=cost_micros+? WHERE day=? AND pool='listen'").bind(more, was.day),
        ]);
      }
      cost += Math.round(Number(l.cost_usd ?? 0) * 1e6) || 0;
      if (!u.again) touched.add(`${u.owner}|${u.meeting}`);
    }
    cursor = j.next_page_cursor ?? '';
    if (!cursor) break;
  }
  if (cost) await count(db, now, 'listen_cost_micros', '', cost).run();
  for (const k of touched) {
    const [owner, meeting] = k.split('|') as [string, string];
    const r = await db
      .prepare(
        `SELECT SUM(l.heard) AS heard, MIN(l.trial) AS trial, MIN(l.plan) AS plan,
           COALESCE((SELECT minutes FROM meetings WHERE owner=?1 AND meeting=?2),0) AS minutes
         FROM listens l WHERE l.owner=?1 AND l.meeting=?2 AND l.again=0 AND l.settled=1`,
      )
      .bind(owner, meeting)
      .first<{ heard: number; trial: number; plan: Plan; minutes: number }>();
    // Sound sent twice after a lost connection, and pauses, are not the
    // customer's to pay: only a clear difference counts. Little is let pass
    // in a short meeting, or many of them would add up.
    if (!r || r.heard / 60 <= r.minutes + Math.min(r.minutes * 0.25 + 5, r.minutes * 0.5 + 1)) continue;
    await count(db, now, 'listen_unreported').run();
    const a = {
      device: '',
      owner,
      plan: r.plan,
      trial: r.trial === 1,
      period: r.trial === 1 ? 'trial' : monthOf(now),
      purchase: owner.startsWith('p:') ? { id: owner.slice(2) } : undefined,
    } as Account;
    await countMeeting(db, s, now, a, meeting, r.heard);
  }
}

/** What the app needs to know before a meeting. */
export async function listenState(env: Env, s: Settings, now: number, a: Account) {
  const { left } = a.plan === 'free' ? { left: 0 } : await leftOf(env.DB, await spansOf(env.DB, s, now, a));
  const offered = s.listen_enabled && Boolean(env.SONIOX_API_KEY);
  return {
    /** Minutes left for it: not cut short by what reports cost. */
    left,
    /** The paid plans have it now: what the plans page may promise. */
    offered,
    on: a.plan !== 'free' && offered,
    over_minutes: s.listen_over_minutes,
    again_times: s.listen_again_times,
  };
}

export const allowListen = (env: Env, now: number, a: Account) => allow(env.DB, now, `lis:${a.device}`, 600);
