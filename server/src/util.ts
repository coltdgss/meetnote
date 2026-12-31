export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly extra: Record<string, unknown> = {},
  ) {
    super(code);
  }
}

export const json = (data: unknown, status = 200): Response =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  });

export const dayOf = (ms: number): string => new Date(ms).toISOString().slice(0, 10);
export const monthOf = (ms: number): string => dayOf(ms).slice(0, 7);

/** First moment of the next calendar month, UTC. */
export function nextMonth(ms: number): number {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1);
}

const hex = (b: ArrayBuffer | Uint8Array): string =>
  [...new Uint8Array(b as ArrayBuffer)].map((x) => x.toString(16).padStart(2, '0')).join('');

export async function sha256(text: string): Promise<string> {
  return hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
}

export const randomHex = (bytes: number): string =>
  hex(crypto.getRandomValues(new Uint8Array(bytes)));

/** Compares hashes, so the time taken says nothing about the secret. */
export async function sameSecret(a: string, b: string | undefined): Promise<boolean> {
  if (!b) return false;
  return (await sha256(a)) === (await sha256(b));
}

/** Reads a JSON object, refusing one larger than [max] bytes. */
export async function readJson(req: Request, max: number): Promise<Record<string, unknown>> {
  if (Number(req.headers.get('content-length') ?? 0) > max) throw new HttpError(413, 'too_large');
  const text = await req.text();
  if (text.length > max) throw new HttpError(413, 'too_large');
  let v: unknown;
  try {
    v = JSON.parse(text);
  } catch {
    throw new HttpError(400, 'bad_json');
  }
  if (v === null || typeof v !== 'object' || Array.isArray(v)) throw new HttpError(400, 'bad_json');
  return v as Record<string, unknown>;
}

/** Adds to a counter that T-HUB reads. */
export const count = (db: D1Database, now: number, name: string, key = '', n = 1) =>
  db
    .prepare(
      'INSERT INTO daily(day,name,key,n) VALUES(?,?,?,?) ON CONFLICT(day,name,key) DO UPDATE SET n=n+excluded.n',
    )
    .bind(dayOf(now), name, key, n);

/** Counts one use of [key] today and says whether it is within [max]. */
export async function allow(db: D1Database, now: number, key: string, max: number): Promise<boolean> {
  const row = await db
    .prepare(
      'INSERT INTO rate(day,key,n) VALUES(?,?,1) ON CONFLICT(day,key) DO UPDATE SET n=n+1 RETURNING n',
    )
    .bind(dayOf(now), key)
    .first<{ n: number }>();
  return (row?.n ?? 1) <= max;
}
