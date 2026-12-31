import { type Account, limits } from './account';
import type { Settings } from './config';

/// A meeting that runs when the minutes end is still transcribed online for a
/// set number of minutes. Those are taken off the next period, once. Nobody
/// is charged money for them: without a next period they lapse.

/** The minutes and AI cost (USD) of the account's current period, less what
 *  the one before went past its end. */
export async function allowance(
  db: D1Database,
  s: Settings,
  a: Account,
): Promise<{ minutes: number; cost: number; debt: number }> {
  const { minutes, cost } = limits(s, a);
  if (a.plan === 'free' || a.trial) return { minutes, cost, debt: 0 };
  const r = await db
    .prepare('SELECT COALESCE(SUM(minutes),0) AS n, SUM(due IS NULL) AS fresh FROM overruns WHERE owner=?1 AND period<>?2 AND (due IS NULL OR due=?2)')
    .bind(a.owner, a.period)
    .first<{ n: number; fresh: number | null }>();
  if (r?.fresh) {
    await db
      .prepare('UPDATE overruns SET due=?2 WHERE owner=?1 AND period<>?2 AND due IS NULL')
      .bind(a.owner, a.period)
      .run();
  }
  const debt = Math.min(r?.n ?? 0, minutes);
  return { minutes: minutes - debt, cost, debt };
}

/** Writes down [n] minutes past the end of the current period. */
export const owe = (db: D1Database, a: Account, n: number) =>
  db
    .prepare(
      `INSERT INTO overruns(owner,period,minutes) VALUES(?,?,?)
       ON CONFLICT(owner,period) DO UPDATE SET minutes=minutes+excluded.minutes`,
    )
    .bind(a.owner, a.period, n);

/** What the next period will be shorter by. */
export async function owed(db: D1Database, a: Account): Promise<number> {
  if (a.plan === 'free') return 0;
  const r = await db
    .prepare('SELECT minutes FROM overruns WHERE owner=? AND period=? AND due IS NULL')
    .bind(a.owner, a.period)
    .first<{ minutes: number }>();
  return r?.minutes ?? 0;
}
