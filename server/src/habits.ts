import { dayOf } from './util';

/// How often subscribers use the app, as counts of people for T-HUB. The
/// database puts each subscription in a group and hands back only totals;
/// nobody's group is stored, and no group smaller than [MIN_GROUP] is.

export const MIN_GROUP = 10;

/** One group of customers. '*' = put together with other values. */
export interface Cell {
  /** Monday of the week they started, or the month (YYYY-MM). */
  start_week: string;
  plan: string;
  country: string;
  habit: string;
  n: number;
}

/** What is given up, in this order, to make a small group large enough. */
const COARSER: ((c: Cell) => Cell)[] = [
  (c) => ({ ...c, country: '*' }),
  (c) => ({ ...c, plan: '*' }),
  (c) => ({ ...c, start_week: c.start_week.slice(0, 7) }),
  (c) => ({ ...c, start_week: '*' }),
  (c) => ({ ...c, habit: '*' }),
];

const keyOf = (c: Cell) => [c.start_week, c.plan, c.country, c.habit].join('|');

function sum(cells: Cell[]): Cell[] {
  const by = new Map<string, Cell>();
  for (const c of cells) {
    const same = by.get(keyOf(c));
    if (same) same.n += c.n;
    else by.set(keyOf(c), { ...c });
  }
  return [...by.values()];
}

/** Joins small groups until each has [min] people. Everybody is counted
 *  exactly once; with fewer than [min] people in all, nothing is left. */
export function joinSmall(cells: Cell[], min = MIN_GROUP): Cell[] {
  const done: Cell[] = [];
  let small = sum(cells);
  for (const coarser of [(c: Cell) => c, ...COARSER]) {
    const next = sum(small.map(coarser));
    done.push(...next.filter((c) => c.n >= min));
    small = next.filter((c) => c.n < min);
  }
  const rest = small[0];
  if (!rest) return sum(done);
  // A few people are left over: they go into the smallest group.
  done.sort((a, b) => a.n - b.n || keyOf(a).localeCompare(keyOf(b)));
  const host = done.shift();
  if (!host) return [];
  return sum([...done, { ...rest, n: host.n + rest.n }]);
}

/** The groups (thresholds are proposals), first match wins:
 *  gone     cancelled, or silent for more than 60 days
 *  new      started at most 7 days ago
 *  cooling  silent for more than 14 days and twice their own usual pause
 *  steady   a meeting in at least 3 of the last 4 weeks
 *  light    everybody else
 *  "Silent" = no meeting processed with AI, the only use the server sees. */
const GROUPS = `
WITH days AS (
  SELECT owner, CAST(julianday(?1)-julianday(day) AS INTEGER) AS age
  FROM meetings WHERE day<=?1 GROUP BY owner, day
), use AS (
  SELECT owner, MIN(age) AS silent, COUNT(DISTINCT CASE WHEN age<28 THEN age/7 END) AS weeks,
    CASE WHEN COUNT(*)>1 THEN (MAX(age)-MIN(age))*1.0/(COUNT(*)-1) ELSE 0 END AS pause
  FROM days GROUP BY owner
), people AS (
  SELECT date(started/1000,'unixepoch','weekday 0','-6 days') AS start_week,
    COALESCE(period,'unknown') AS plan, COALESCE(country,'unknown') AS country,
    state='expired' OR cancel_at IS NOT NULL AS cancelled, age,
    COALESCE(silent,age) AS silent, COALESCE(weeks,0) AS weeks, COALESCE(pause,0) AS pause
  FROM (
    SELECT id, period, country, state, cancel_at, COALESCE(trial_at,paid_at) AS started,
      CAST(julianday(?1)-julianday(date(COALESCE(trial_at,paid_at)/1000,'unixepoch')) AS INTEGER) AS age
    FROM purchases WHERE test=0 AND COALESCE(trial_at,paid_at) IS NOT NULL
  ) LEFT JOIN use ON owner='p:'||id
)
SELECT start_week, plan, country,
  CASE WHEN cancelled THEN 'gone' WHEN age<=7 THEN 'new' WHEN silent>60 THEN 'gone'
    WHEN silent>14 AND silent>2*pause THEN 'cooling' WHEN weeks>=3 THEN 'steady'
    ELSE 'light' END AS habit,
  COUNT(*) AS n
FROM people GROUP BY 1,2,3,4`;

/** Tonight's totals. Each week keeps only its latest night. */
export async function saveHabits(db: D1Database, now: number): Promise<void> {
  const today = dayOf(now);
  const { results } = await db.prepare(GROUPS).bind(today).all<Cell>();
  await db.batch([
    db.prepare("DELETE FROM habits WHERE day>=date(?,'weekday 0','-6 days')").bind(today),
    db
      .prepare(
        `INSERT INTO habits(day,start_week,plan,country,habit,n)
         SELECT ?1, value->>'start_week', value->>'plan', value->>'country', value->>'habit', value->>'n'
         FROM json_each(?2)`,
      )
      .bind(today, JSON.stringify(joinSmall(results))),
  ]);
}
