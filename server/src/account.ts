import { type Env, MAX_DEVICES, PACK_DAYS, PACKS, type Plan, type Settings, TERMS } from './config';
import { allowance, owed } from './debt';
import { acknowledge, type Fetch, fetchSubscription, fetchTerm, type PlaySub } from './google';
import { checkDue } from './appcheck';
import { listenState } from './listen';
import { installCode } from './guard';
import { packsLeft } from './packs';
import { allow, count, dayOf, HttpError, monthOf, nextMonth, randomHex, sha256 } from './util';

export interface Purchase {
  id: string;
  token: string;
  product: string;
  plan: Plan;
  state: string;
  expires_at: number;
  auto_renew: number;
  trial: number;
  /** When Play was last asked. */
  checked_at?: number;
}

export interface Account {
  device: string;
  /** When Google Play last confirmed the app of this install. */
  appOkAt: number;
  plan: Plan;
  /** Subscribed, but nothing has been paid yet: smaller limits. */
  trial: boolean;
  /** Who the usage is counted for. */
  owner: string;
  period: string;
  purchase?: Purchase;
}

/** An anonymous key for one install: no email, no name, no phone id. */
export async function register(env: Env, s: Settings, now: number, ip: string, appOk = false): Promise<string> {
  const who = await sha256(`${dayOf(now)}|${ip}|${env.HUB_OWNER_TOKEN ?? ''}`);
  if (!(await allow(env.DB, now, `reg:${who}`, s.register_per_ip))) {
    throw new HttpError(429, 'too_many_installs');
  }
  const id = randomHex(12);
  const secret = randomHex(24);
  await env.DB.batch([
    env.DB
      .prepare('INSERT INTO devices(id,secret_hash,created_day,last_day,app_ok_at) VALUES(?,?,?,?,?)')
      .bind(id, await sha256(secret), dayOf(now), dayOf(now), appOk ? now : null),
    count(env.DB, now, 'installs'),
    count(env.DB, now, 'active'),
  ]);
  return `${id}.${secret}`;
}

const DAY = 86_400_000;

export const expire = (db: D1Database, token: string) =>
  db
    .prepare("UPDATE purchases SET state='expired', cancel_at=COALESCE(cancel_at,expires_at) WHERE token=?")
    .bind(token);

/** States in which Play says the customer keeps access. */
const ENTITLED = new Set(['active', 'in_grace_period', 'canceled']);

export const entitled = (p: Purchase, now: number): boolean =>
  ENTITLED.has(p.state) && p.expires_at > now;

export async function authenticate(
  env: Env,
  http: Fetch,
  now: number,
  req: Request,
): Promise<Account> {
  const m = /^Bearer ([0-9a-f]{24})\.([0-9a-f]{48})$/.exec(req.headers.get('authorization') ?? '');
  if (!m) throw new HttpError(401, 'unauthorized');
  const [, id, secret] = m as unknown as [string, string, string];
  const d = await env.DB
    .prepare('SELECT secret_hash, last_day, purchase_id, app_ok_at FROM devices WHERE id=?')
    .bind(id)
    .first<{ secret_hash: string; last_day: string; purchase_id: string | null; app_ok_at: number | null }>();
  if (!d || d.secret_hash !== (await sha256(secret))) throw new HttpError(401, 'unauthorized');
  const today = dayOf(now);
  if (d.last_day !== today) {
    await env.DB.batch([
      env.DB.prepare('UPDATE devices SET last_day=? WHERE id=?').bind(today, id),
      count(env.DB, now, 'active'),
    ]);
  }
  let p = d.purchase_id
    ? await env.DB.prepare('SELECT * FROM purchases WHERE id=?').bind(d.purchase_id).first<Purchase>()
    : null;
  // Past its end by our copy: it may have renewed since. In the grace period:
  // the customer may have put the payment right. So ask Play, at most a few
  // times an hour. And once a day for every plan in use: its money may have
  // been given back without a notice reaching us.
  const unsure =
    p && (p.state === 'in_grace_period' || !entitled(p, now) || now - (p.checked_at ?? 0) > DAY);
  if (p && unsure && !['expired', 'pending_purchase_canceled'].includes(p.state)) {
    const hour = Math.floor(now / 3.6e6);
    if (await allow(env.DB, now, `chk:${hour}:${p.id}`, 6)) {
      try {
        p = await savePurchase(env, http, now, p.token);
      } catch (e) {
        if (!(e instanceof HttpError)) throw e;
        // Play no longer knows it. Any other trouble is not the customer's.
        // A plan paid for years ahead only ends by Play's word that it was
        // paid back: that comes with the list of refunds too.
        if (e.code === 'purchase_not_found' && !Object.hasOwn(TERMS, p.product)) {
          await expire(env.DB, p.token).run();
          p = { ...p, state: 'expired' };
        }
      }
    }
  }
  const paid = p !== null && entitled(p, now);
  const trial = paid && p!.trial === 1;
  return {
    device: id,
    appOkAt: d.app_ok_at ?? 0,
    plan: paid ? p!.plan : 'free',
    trial,
    owner: paid ? `p:${p!.id}` : `d:${id}`,
    // The trial may cross into a new month: it is counted as one span.
    period: trial ? 'trial' : monthOf(now),
    purchase: p ?? undefined,
  };
}

interface Known {
  id: string;
  trial: number;
  state: string;
  expires_at: number;
  trial_at: number | null;
  paid_at: number | null;
  cancel_at: number | null;
}

/** When the first paid period began, as closely as Play lets us tell. */
function firstPaid(sub: PlaySub, known: Known | null, now: number): number | null {
  if (known?.paid_at) return known.paid_at;
  const failing = known?.state === 'in_grace_period' || known?.state === 'on_hold';
  if (sub.trial || !(sub.state === 'active' || (sub.state === 'canceled' && !failing))) return null;
  if (!known?.trial_at) return sub.startedAt ?? now;
  // Paid when the trial ended, unless the payment had to be tried again.
  return failing ? now : Math.min(known.expires_at, now);
}

/** Asks Play about [token] and keeps the answer. [product]: what the app says
 *  was bought, only to know which of Play's lists to ask. */
export async function savePurchase(
  env: Env,
  http: Fetch,
  now: number,
  token: string,
  product?: string,
): Promise<Purchase> {
  const kept = await env.DB.prepare('SELECT product FROM purchases WHERE token=?').bind(token).first<{ product: string }>();
  const term = Object.hasOwn(TERMS, kept?.product ?? product ?? '');
  const sub = await (term ? fetchTerm : fetchSubscription)(env, http, now, token);
  const find = (where: string, value: string) =>
    env.DB
      .prepare(`SELECT id, trial, state, expires_at, trial_at, paid_at, cancel_at FROM purchases WHERE ${where}=?`)
      .bind(value)
      .first<Known>();
  const known = (await find('token', token)) ?? (sub.linkedToken ? await find('token', sub.linkedToken) : null);
  const id = known?.id ?? (await sha256(token));
  // Play still reports on a token after a newer one took its place: that
  // must not overwrite the newer one, nor count as another customer.
  if (!known && (sub.cancel?.by === 'replaced' || (await find('id', id)))) {
    throw new HttpError(402, 'purchase_replaced');
  }
  // The first payment after a trial failed: still nothing paid.
  const unpaid = sub.trial || (sub.state === 'in_grace_period' && known?.trial === 1);
  const row = {
    id,
    token,
    product: sub.product,
    plan: sub.plan,
    state: sub.state,
    expires_at: sub.expiresAt,
    auto_renew: sub.autoRenew ? 1 : 0,
    trial: unpaid ? 1 : 0,
  };
  await env.DB
    .prepare(
      `INSERT INTO purchases(id,token,product,plan,state,expires_at,auto_renew,trial,test,currency,price_micros,period,checked_at,
         trial_at,paid_at,cancel_at,cancel_by,cancel_reason,country)
       VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
       ON CONFLICT(id) DO UPDATE SET token=excluded.token, product=excluded.product, plan=excluded.plan,
         state=excluded.state, expires_at=excluded.expires_at, auto_renew=excluded.auto_renew,
         trial=excluded.trial, test=excluded.test, currency=excluded.currency,
         price_micros=excluded.price_micros, period=excluded.period, checked_at=excluded.checked_at,
         trial_at=excluded.trial_at, paid_at=excluded.paid_at, cancel_at=excluded.cancel_at,
         cancel_by=excluded.cancel_by, cancel_reason=excluded.cancel_reason,
         country=COALESCE(excluded.country,country)`,
    )
    .bind(
      id,
      token,
      row.product,
      row.plan,
      row.state,
      row.expires_at,
      row.auto_renew,
      row.trial,
      sub.test ? 1 : 0,
      sub.currency ?? null,
      sub.priceMicros ?? null,
      sub.period ?? null,
      now,
      known?.trial_at ?? (sub.trial ? (sub.startedAt ?? now) : null),
      firstPaid(sub, known, now),
      sub.cancel ? (sub.cancel.at ?? known?.cancel_at ?? Math.min(sub.expiresAt, now)) : null,
      sub.cancel?.by ?? null,
      sub.cancel?.reason ?? null,
      sub.country ?? null,
    )
    .run();
  if (!sub.acknowledged && entitled(row, now)) {
    await acknowledge(env, http, now, sub.product, token);
  }
  return row;
}

/** Links this install to a purchase; the longest linked one gives way. */
export async function claimPurchase(
  env: Env,
  http: Fetch,
  s: Settings,
  now: number,
  device: string,
  token: string,
  product?: string,
): Promise<Purchase> {
  const p = await savePurchase(env, http, now, token, product);
  if (!entitled(p, now)) {
    const ended = Object.hasOwn(TERMS, p.product);
    throw new HttpError(402, ended ? 'purchase_ended' : 'purchase_not_active', { state: p.state });
  }
  const was = await env.DB
    .prepare('SELECT purchase_id FROM devices WHERE id=?')
    .bind(device)
    .first<{ purchase_id: string | null }>();
  const linking = was?.purchase_id !== p.id;
  if (linking) {
    const month = await env.DB
      .prepare('SELECT COUNT(*) AS n FROM links WHERE purchase_id=? AND at>?')
      .bind(p.id, now - 30 * DAY)
      .first<{ n: number }>();
    if ((month?.n ?? 0) >= s.device_links) {
      await count(env.DB, now, 'device_limit').run();
      throw new HttpError(409, 'too_many_devices');
    }
  }
  await env.DB.batch([
    ...(linking ? [env.DB.prepare('INSERT INTO links(purchase_id,at) VALUES(?,?)').bind(p.id, now)] : []),
    // Subscribed anew after the old subscription ended: what it owes and its
    // extra minutes come along.
    env.DB
      .prepare(
        `UPDATE OR IGNORE overruns SET owner='p:'||?1 WHERE owner='p:'||(SELECT purchase_id FROM devices WHERE id=?2)
         AND due IS NULL AND substr(owner,3) NOT IN (SELECT id FROM purchases
           WHERE state IN ('active','in_grace_period','canceled') AND expires_at>?3)`,
      )
      .bind(p.id, device, now),
    env.DB
      .prepare(
        `UPDATE packs SET purchase_id=?1 WHERE purchase_id=(SELECT purchase_id FROM devices WHERE id=?2)
         AND purchase_id NOT IN (SELECT id FROM purchases
           WHERE state IN ('active','in_grace_period','canceled') AND expires_at>?3)`,
      )
      .bind(p.id, device, now),
    env.DB
      .prepare('UPDATE devices SET purchase_id=?, linked_at=? WHERE id=?')
      .bind(p.id, now, device),
    env.DB
      .prepare(
        `UPDATE devices SET purchase_id=NULL WHERE purchase_id=?1 AND id NOT IN
         (SELECT id FROM devices WHERE purchase_id=?1 ORDER BY linked_at DESC, id=?2 DESC LIMIT ?3)`,
      )
      .bind(p.id, device, MAX_DEVICES),
    count(env.DB, now, 'purchase_verified', p.product),
  ]);
  return p;
}

/** Minutes and AI cost (USD) allowed in the account's current span. */
export const limits = (s: Settings, a: Account): { minutes: number; cost: number } =>
  a.plan === 'free'
    ? { minutes: 0, cost: 0 }
    : a.trial
      ? { minutes: s.trial_minutes, cost: s.trial_cost_usd }
      : a.plan === 'plus'
        ? { minutes: s.plus_minutes, cost: s.plus_cost_usd }
        : { minutes: s.pro_minutes, cost: s.pro_cost_usd };

/** The launch price, while there is one: its end is real, so it is worked out
 *  here and not in the app. Test purchases do not use it up. */
async function launch(env: Env, s: Settings, now: number) {
  if (s.launch_until <= now || s.launch_customers <= 0) return null;
  const n = await env.DB.prepare('SELECT COUNT(*) AS n FROM purchases WHERE test=0').first<{ n: number }>();
  return (n?.n ?? 0) < s.launch_customers ? { until: s.launch_until, customers: s.launch_customers } : null;
}

export async function me(env: Env, s: Settings, now: number, a: Account) {
  const u = await env.DB
    .prepare('SELECT minutes, cost_micros FROM usage WHERE owner=? AND period=?')
    .bind(a.owner, a.period)
    .first<{ minutes: number; cost_micros: number }>();
  const pro = a.plan === 'pro';
  const paid = a.plan !== 'free';
  const { minutes, cost, debt } = await allowance(env.DB, s, a);
  const used = Math.min(u?.minutes ?? 0, minutes);
  // The last few cents are not enough for a report, so nothing is left then:
  // the app must not show minutes that would be refused.
  const spent = (u?.cost_micros ?? 0) >= cost * 0.95 * 1e6;
  const extra = await packsLeft(env.DB, now, a);
  return {
    code: installCode(a.device),
    plan: a.plan,
    minutes_limit: minutes,
    minutes_used: spent ? minutes : used,
    /** Taken off this period, and to be taken off the next one. */
    debt_minutes: debt,
    owed_minutes: await owed(env.DB, a),
    resets_at: paid && !a.trial ? nextMonth(now) : null,
    pro_minutes: s.pro_minutes,
    plus_minutes: s.plus_minutes,
    trial_minutes: s.trial_minutes,
    extra_minutes: extra.minutes,
    extra_expires_at: extra.expires_at,
    /** Minutes of each pack on sale, by its product id in Play. */
    packs: PACKS,
    pack_days: PACK_DAYS,
    /** Years of each plan bought once, by its product id in Play. */
    terms: Object.fromEntries(Object.entries(TERMS).map(([id, t]) => [id, t.years])),
    launch: await launch(env, s, now),
    listen: await listenState(env, s, now, a),
    /** The app should show again that it is the real one. */
    app_check: checkDue(env, now, a),
    subscription: a.purchase
      ? {
          product: a.purchase.product,
          state: a.purchase.state,
          expires_at: a.purchase.expires_at,
          auto_renew: a.purchase.auto_renew === 1,
          trial: a.purchase.trial === 1,
        }
      : null,
    flags: {
      ai: s.ai_enabled && (!a.trial || s.ai_trial_enabled),
      live_notes: pro && s.live_notes,
      report_mix: s.report_mix,
      report_translate: s.report_translate,
      sales: s.sales_enabled,
      terms: s.sales_enabled && s.term_sales_enabled,
      packs: paid && !a.trial && s.pack_sales_enabled,
    },
  };
}

/** Everything kept about this install goes, with the list of its meetings.
 *  Only a connection whose length is not known yet stays until it is, without
 *  the install, or its minutes would never be counted (nightly deletes it).
 *  The purchase record and its totals stay, as the proof of payment and of
 *  use, but no longer point to any install. */
export async function forget(env: Env, a: Account): Promise<void> {
  const owners = [a.owner, a.purchase ? `p:${a.purchase.id}` : a.owner];
  await env.DB.batch([
    env.DB
      .prepare("UPDATE listens SET forget=1, closed=1, device='' WHERE owner IN (?,?) AND settled=0")
      .bind(...owners),
    env.DB.prepare('DELETE FROM listens WHERE owner IN (?,?) AND forget=0').bind(...owners),
    env.DB
      .prepare(
        `DELETE FROM meetings WHERE owner IN (?,?) AND NOT EXISTS
         (SELECT 1 FROM listens l WHERE l.owner=meetings.owner AND l.meeting=meetings.meeting)`,
      )
      .bind(...owners),
    env.DB.prepare('DELETE FROM devices WHERE id=?').bind(a.device),
  ]);
}
