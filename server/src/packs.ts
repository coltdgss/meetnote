import type { Account } from './account';
import { type Env, PACK_DAYS, PACKS, type Settings } from './config';
import { consumePack, type Fetch, fetchPack } from './google';
import { count, HttpError, sha256 } from './util';

/// Extra AI minutes, bought once at a time on top of a subscription. A pack belongs to
/// the subscription, so all its devices use it. It is used after the month's
/// own minutes, the one that ends first before the others.

/** Something minutes and AI cost are taken from: the month, or a pack. */
export interface Span {
  owner: string;
  period: string;
  minutes: number;
  /** AI cost allowed, in USD. */
  cost: number;
  pack?: boolean;
}

interface Row {
  id: string;
  minutes: number;
  cost_usd: number;
  expires_at: number;
  used: number | null;
  spent: number | null;
}

const ownerOf = (id: string) => `k:${id}`;

async function valid(db: D1Database, now: number, a: Account): Promise<Row[]> {
  if (!a.purchase) return [];
  const { results } = await db
    .prepare(
      `SELECT k.id, k.minutes, k.cost_usd, k.expires_at, u.minutes AS used, u.cost_micros AS spent
       FROM packs k LEFT JOIN usage u ON u.owner='k:'||k.id AND u.period='pack'
       WHERE k.purchase_id=? AND k.refunded=0 AND k.expires_at>? ORDER BY k.expires_at, k.id`,
    )
    .bind(a.purchase.id, now)
    .all<Row>();
  return results.filter((k) => (k.used ?? 0) < k.minutes && (k.spent ?? 0) < k.cost_usd * 1e6);
}

/** The packs a request may use. The free trial keeps to its own limit. */
export async function packSpans(db: D1Database, now: number, a: Account): Promise<Span[]> {
  if (a.plan === 'free' || a.trial) return [];
  return (await valid(db, now, a)).map((k) => ({
    owner: ownerOf(k.id),
    period: 'pack',
    minutes: k.minutes,
    cost: k.cost_usd,
    pack: true,
  }));
}

/** Minutes left in packs, also while there is no plan to use them with. */
export async function packsLeft(db: D1Database, now: number, a: Account) {
  const all = await valid(db, now, a);
  return {
    minutes: all.reduce((n, k) => n + k.minutes - (k.used ?? 0), 0),
    /** When the first of them ends. */
    expires_at: all[0]?.expires_at ?? null,
  };
}

/** Adds the minutes of a pack Play confirms, once per purchase. Play lets
 *  the same product be bought again only after it was consumed; one we never
 *  confirm is refunded by Play after three days. */
export async function claimPack(
  env: Env,
  http: Fetch,
  s: Settings,
  now: number,
  a: Account,
  token: string,
): Promise<void> {
  const id = await sha256(token);
  const known = await env.DB.prepare('SELECT product, consumed FROM packs WHERE id=?')
    .bind(id)
    .first<{ product: string; consumed: number }>();
  let product = known?.product ?? '';
  if (!known) {
    if (a.plan === 'free' || !a.purchase) throw new HttpError(402, 'subscription_required');
    const p = await fetchPack(env, http, now, token);
    if (p.state === 'pending') throw new HttpError(402, 'purchase_not_active', { state: p.state });
    if (p.state !== 'purchased' || p.consumed) throw new HttpError(402, 'purchase_used');
    // Minutes go by what Play says was paid for, whatever the app claims.
    product = p.product ?? '';
    const minutes = PACKS[product];
    if (!minutes) throw new HttpError(402, 'purchase_not_found');
    const r = await env.DB
      .prepare(
        `INSERT OR IGNORE INTO packs(id,token,product,purchase_id,minutes,cost_usd,bought_at,expires_at,consumed,refunded,test,country)
         VALUES(?,?,?,?,?,?,?,?,0,0,?,?)`,
      )
      .bind(
        id,
        token,
        product,
        a.purchase.id,
        minutes,
        (minutes / 60) * s.pack_cost_per_hour_usd,
        p.boughtAt,
        p.boughtAt + PACK_DAYS * 86_400_000,
        p.test ? 1 : 0,
        p.country ?? null,
      )
      .run();
    if (r.meta.changes > 0 && !p.test) await count(env.DB, now, 'pack_bought', product).run();
  }
  if (!known?.consumed) await consume(env, http, now, id, product, token);
}

/** The minutes are there already: when Play cannot be told now, the next
 *  night does it. */
async function consume(
  env: Env,
  http: Fetch,
  now: number,
  id: string,
  product: string,
  token: string,
): Promise<void> {
  try {
    await consumePack(env, http, now, product, token);
    await env.DB.prepare('UPDATE packs SET consumed=1 WHERE id=?').bind(id).run();
  } catch (e) {
    if (!(e instanceof HttpError)) throw e;
    console.error('pack not consumed', e.code);
  }
}

export async function consumeLate(env: Env, http: Fetch, now: number): Promise<void> {
  const { results } = await env.DB
    .prepare('SELECT id, product, token FROM packs WHERE consumed=0 AND refunded=0 AND bought_at>? LIMIT 40')
    .bind(now - 30 * 86_400_000)
    .all<{ id: string; product: string; token: string }>();
  for (const { id, product, token } of results) await consume(env, http, now, id, product, token);
}

/** Play gave the money back. False when [token] is not a pack of ours. */
export async function refundPack(env: Env, now: number, token: string): Promise<boolean> {
  const id = await sha256(token);
  const k = await env.DB
    .prepare('SELECT product, refunded, test FROM packs WHERE id=?')
    .bind(id)
    .first<{ product: string; refunded: number; test: number }>();
  if (!k) return false;
  if (!k.refunded) {
    await env.DB.batch([
      env.DB.prepare('UPDATE packs SET refunded=1 WHERE id=?').bind(id),
      ...(k.test ? [] : [count(env.DB, now, 'pack_refunded', k.product)]),
    ]);
  }
  return true;
}
