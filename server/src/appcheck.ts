import type { Env } from './config';
import { accessToken, type Fetch } from './google';
import { allow, count, HttpError } from './util';

/// Asks Google Play whether a new install is our app, unchanged, on a real
/// phone (Play Integrity). APP_CHECK in wrangler.toml: "off", "watch" (only
/// counted, to see how many real customers would fail) or "on".

interface Verdict {
  requestDetails?: { requestPackageName?: string; nonce?: string; timestampMillis?: string };
  appIntegrity?: { appRecognitionVerdict?: string; packageName?: string };
  deviceIntegrity?: { deviceRecognitionVerdict?: string[] };
}

const FRESH_MS = 10 * 60_000;

async function judge(
  env: Env,
  http: Fetch,
  now: number,
  nonce: unknown,
  proof: unknown,
): Promise<'ok' | 'missing' | 'stale' | 'changed_app' | 'device'> {
  if (typeof nonce !== 'string' || !/^[\w-]{16,100}$/.test(nonce)) return 'missing';
  if (typeof proof !== 'string' || !proof || proof.length > 20_000) return 'missing';
  const token = await accessToken(env, http, now, 'playintegrity');
  const res = await http(`https://playintegrity.googleapis.com/v1/${env.PLAY_PACKAGE}:decodeIntegrityToken`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ integrity_token: proof }),
  });
  // 400: not a token of our app.
  if (res.status === 400) return 'changed_app';
  if (!res.ok) throw new HttpError(503, 'try_again');
  const v = ((await res.json()) as { tokenPayloadExternal?: Verdict }).tokenPayloadExternal ?? {};
  const r = v.requestDetails ?? {};
  if (r.requestPackageName !== env.PLAY_PACKAGE || r.nonce?.replace(/=+$/, '') !== nonce) return 'changed_app';
  if (Math.abs(now - Number(r.timestampMillis)) > FRESH_MS || !(await allow(env.DB, now, `once:${nonce}`, 1))) {
    return 'stale';
  }
  if (v.appIntegrity?.appRecognitionVerdict !== 'PLAY_RECOGNIZED' || v.appIntegrity.packageName !== env.PLAY_PACKAGE) {
    return 'changed_app';
  }
  return v.deviceIntegrity?.deviceRecognitionVerdict?.includes('MEETS_DEVICE_INTEGRITY') ? 'ok' : 'device';
}

export async function checkApp(
  env: Env,
  http: Fetch,
  now: number,
  body: Record<string, unknown>,
): Promise<void> {
  const mode = env.APP_CHECK;
  if (mode !== 'on' && mode !== 'watch') return;
  let verdict: string;
  try {
    verdict = await judge(env, http, now, body.nonce, body.proof);
  } catch (e) {
    if (mode === 'on') throw e;
    verdict = 'error';
  }
  await count(env.DB, now, 'app_check', verdict).run();
  if (mode === 'on' && verdict !== 'ok') throw new HttpError(403, 'not_allowed');
}
