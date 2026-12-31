import { APP_CODE, DEFAULTS, type Env, loadSettings, PRICES, type Settings } from './config';
import { count, dayOf, HttpError, sameSecret } from './util';

/// What T-HUB reads and changes. Two keys: the Owner's may change every
/// setting, the one for automation may only lower limits and switch off.

export type Role = 'owner' | 'auto';

export async function hubRole(env: Env, req: Request): Promise<Role> {
  const t = (req.headers.get('authorization') ?? '').replace(/^Bearer /, '');
  if (t && (await sameSecret(t, env.HUB_OWNER_TOKEN))) return 'owner';
  if (t && (await sameSecret(t, env.HUB_AUTO_TOKEN))) return 'auto';
  throw new HttpError(401, 'unauthorized');
}

const DAY = 86_400_000;

export async function metrics(env: Env, now: number, url: URL) {
  const day = /^\d{4}-\d{2}-\d{2}$/;
  const to = url.searchParams.get('to') ?? dayOf(now);
  const from = url.searchParams.get('from') ?? dayOf(now - 29 * DAY);
  if (!day.test(from) || !day.test(to) || from > to) throw new HttpError(400, 'bad_range');
  const db = env.DB;
  const [rows, subs, price, habits, spend, settings] = await Promise.all([
    db
      .prepare('SELECT day, name, key, n FROM daily WHERE day BETWEEN ? AND ? ORDER BY day, name, key')
      .bind(from, to)
      .all<{ day: string; name: string; key: string; n: number }>(),
    db
      .prepare(
        `SELECT state, trial, auto_renew, COUNT(*) AS n FROM purchases
         WHERE expires_at>? AND test=0 GROUP BY state, trial, auto_renew`,
      )
      .bind(now)
      .all(),
    // What renews, in the money customers pay in, before fees and tax.
    db
      .prepare(
        `SELECT period, currency, COUNT(*) AS n, SUM(price_micros) AS price_micros FROM purchases
         WHERE expires_at>? AND test=0 AND trial=0 AND auto_renew=1
           AND state IN ('active','in_grace_period') GROUP BY period, currency`,
      )
      .bind(now)
      .all(),
    // Already joined into groups of at least 10 people (habits.ts).
    db
      .prepare(
        `SELECT day, start_week, plan, country, habit, n FROM habits
         WHERE day BETWEEN ? AND ? ORDER BY day, start_week, plan, country, habit`,
      )
      .bind(from, to)
      .all(),
    db
      .prepare(
        `SELECT COALESCE(SUM(CASE WHEN pool='listen' THEN 0 ELSE cost_micros END),0) AS ai,
           COALESCE(SUM(CASE WHEN pool='listen' THEN cost_micros ELSE 0 END),0) AS listen
         FROM spend WHERE day=?`,
      )
      .bind(dayOf(now))
      .first<{ ai: number; listen: number }>(),
    loadSettings(db),
  ]);
  const days: Record<string, Record<string, number>> = {};
  for (const r of rows.results) {
    (days[r.day] ??= {})[r.key ? `${r.name}.${r.key}` : r.name] = r.n;
  }
  return {
    gic_version: 1,
    app_code: APP_CODE,
    generated_at: new Date(now).toISOString(),
    from,
    to,
    days,
    subscriptions: subs.results,
    renewing: price.results,
    habits: habits.results,
    today: {
      ai_cost_usd: (spend?.ai ?? 0) / 1e6,
      ai_cost_cap_usd: settings.daily_cost_usd,
      listen_cost_usd: (spend?.listen ?? 0) / 1e6,
      listen_cost_cap_usd: settings.daily_listen_cost_usd,
    },
    health: {
      ai_key: Boolean(env.ANTHROPIC_API_KEY),
      speech_key: Boolean(env.SONIOX_API_KEY),
      play_access: Boolean(env.GOOGLE_SERVICE_ACCOUNT),
      play_notifications: Boolean(env.RTDN_SECRET),
    },
    settings,
  };
}

/** Upper bounds, so a slip of the finger cannot open the wallet. */
const MAX: Partial<Record<keyof Settings, number>> = {
  trial_minutes: 600,
  pro_minutes: 6000,
  plus_minutes: 6000,
  // 1 January 2100.
  launch_until: 4_102_444_800_000,
  launch_customers: 1_000_000,
  pack_cost_per_hour_usd: 6,
  listen_over_minutes: 240,
  listen_again_times: 5,
  // Soniox ends a connection after 300 minutes.
  listen_session_minutes: 290,
  listen_unproven_minutes: 1440,
  daily_listen_cost_usd: 500,
  daily_trial_listen_cost_usd: 100,
  device_links: 100,
  trial_cost_usd: 10,
  pro_cost_usd: 50,
  plus_cost_usd: 50,
  daily_cost_usd: 500,
  daily_trial_cost_usd: 100,
  register_per_ip: 1000,
};

export async function changeSettings(
  env: Env,
  now: number,
  role: Role,
  patch: Record<string, unknown>,
): Promise<Settings> {
  const old = (await loadSettings(env.DB)) as unknown as Record<string, unknown>;
  const keys = Object.keys(patch);
  if (keys.length === 0) throw new HttpError(400, 'nothing_to_change');
  for (const k of keys) {
    const v = patch[k];
    const was = old[k];
    if (!(k in DEFAULTS) || typeof v !== typeof was) throw new HttpError(400, 'bad_setting', { key: k });
    if (typeof v === 'number' && (!Number.isFinite(v) || v < 0 || v > MAX[k as keyof Settings]!)) {
      throw new HttpError(400, 'out_of_range', { key: k, max: MAX[k as keyof Settings] });
    }
    if (typeof v === 'string' && !(v in PRICES)) throw new HttpError(400, 'unknown_model', { key: k });
    if (role === 'auto') {
      // Off means the main model writes everything again, which costs more.
      const dearer = (k === 'report_mix' || k === 'report_translate') && v !== was;
      const lower = dearer ? false : typeof v === 'number' ? v <= (was as number) : v === false || v === was;
      if (!lower) throw new HttpError(403, 'owner_only', { key: k });
    }
  }
  await env.DB.batch([
    ...keys.flatMap((k) => [
      env.DB
        .prepare(
          'INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
        )
        .bind(k, JSON.stringify(patch[k])),
      env.DB
        .prepare('INSERT INTO audit(at,actor,key,old,new) VALUES(?,?,?,?,?)')
        .bind(now, role, k, JSON.stringify(old[k]), JSON.stringify(patch[k])),
    ]),
    count(env.DB, now, 'settings_changed', role),
  ]);
  return loadSettings(env.DB);
}

export async function auditLog(env: Env) {
  const r = await env.DB.prepare('SELECT * FROM audit ORDER BY at DESC LIMIT 200').all();
  return { entries: r.results };
}
