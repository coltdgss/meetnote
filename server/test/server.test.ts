import { readFileSync } from 'node:fs';
import { generateKeyPairSync } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { getPlatformProxy } from 'wrangler';
import { costMicros, UsageReader } from '../src/ai';
import { DEFAULTS, type Env } from '../src/config';
import { handle, nightly } from '../src/index';

let platform: { dispose(): Promise<void> };
let env: Env;
let now: number;
let pending: Promise<unknown>[];
/** What the fake Play answers, by purchase token. */
let play: Record<string, Record<string, unknown>>;
let calls: { url: string; init?: RequestInit }[];
let aiAnswer: () => Response;

const { privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});

const sse = (output = 1000, input = 2000) =>
  [
    { type: 'message_start', message: { usage: { input_tokens: 10, cache_creation_input_tokens: input, output_tokens: 1 } } },
    { type: 'content_block_delta', delta: { type: 'text_delta', text: '{"ok":1}' } },
    { type: 'message_delta', delta: { stop_reason: 'end_turn' }, usage: { output_tokens: output } },
    { type: 'message_stop' },
  ]
    .map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`)
    .join('');

const http = (async (input: RequestInfo | URL, init?: RequestInit) => {
  const url = String(input instanceof Request ? input.url : input);
  calls.push({ url, init });
  if (url.startsWith('https://oauth2.googleapis.com')) return Response.json({ access_token: 'g', expires_in: 3600 });
  if (url.includes(':acknowledge')) return new Response('');
  if (url.includes('subscriptionsv2')) {
    const p = play[decodeURIComponent(url.split('/tokens/')[1]!)];
    return p ? Response.json(p) : new Response('', { status: 404 });
  }
  if (url.startsWith('https://api.anthropic.com')) return aiAnswer();
  throw new Error(`unexpected ${url}`);
}) as typeof fetch;

const sub = (over: Record<string, unknown> = {}, item: Record<string, unknown> = {}) => ({
  subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
  acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING',
  lineItems: [
    {
      productId: 'meetnote_pro',
      expiryTime: new Date(now + 30 * 864e5).toISOString(),
      autoRenewingPlan: { autoRenewEnabled: true, recurringPrice: { currencyCode: 'USD', units: '9', nanos: 990000000 } },
      offerDetails: { basePlanId: 'monthly' },
      ...item,
    },
  ],
  ...over,
});

async function call(method: string, path: string, token?: string, body?: unknown, ip = '1.1.1.1') {
  const res = await handle(
    new Request(`https://x${path}`, {
      method,
      headers: { 'cf-connecting-ip': ip, ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    }),
    env,
    { http, now: () => now, waitUntil: (p) => void pending.push(p) },
  );
  const text = await res.text();
  await Promise.all(pending);
  let data: any = text;
  try {
    data = JSON.parse(text);
  } catch {}
  return { status: res.status, data };
}

const join = async (ip?: string) => (await call('POST', '/v1/register', undefined, undefined, ip)).data.token as string;
const ask = (over: Record<string, unknown> = {}) => ({
  system: 'Write the minutes.',
  user: 'SECRET-TRANSCRIPT hello',
  schema: { type: 'object' },
  mode: 'deep',
  meeting: 'a'.repeat(32),
  minutes: 30,
  ...over,
});
const set = (patch: unknown, key = 'owner-key') => call('PATCH', '/v1/hub/settings', key, patch);

beforeAll(async () => {
  const proxy = await getPlatformProxy<Env>({ persist: false });
  platform = proxy;
  const { DB } = proxy.env;
  const sql = readFileSync('migrations/0001_init.sql', 'utf8').replace(/--.*$/gm, '');
  for (const q of sql.split(';')) if (q.trim()) await DB.prepare(q).run();
  env = {
    DB,
    PLAY_PACKAGE: 'com.gsslabs.meetnote',
    ANTHROPIC_API_KEY: 'k',
    GOOGLE_SERVICE_ACCOUNT: JSON.stringify({ client_email: 'a@b', private_key: privateKey }),
    RTDN_SECRET: 'rtdn',
    HUB_OWNER_TOKEN: 'owner-key',
    HUB_AUTO_TOKEN: 'auto-key',
  };
});
afterAll(() => platform.dispose());
beforeEach(async () => {
  now = Date.UTC(2027, 0, 10, 12);
  pending = [];
  play = {};
  calls = [];
  aiAnswer = () => new Response(sse(), { headers: { 'content-type': 'text/event-stream' } });
  for (const t of ['devices', 'purchases', 'usage', 'meetings', 'spend', 'daily', 'rate', 'settings', 'audit']) {
    await env.DB.prepare(`DELETE FROM ${t}`).run();
  }
});

describe('installs', () => {
  it('gives an anonymous key and the free plan', async () => {
    const t = await join();
    const { data } = await call('GET', '/v1/me', t);
    expect(data).toMatchObject({ plan: 'free', minutes_limit: 90, minutes_used: 0, resets_at: null, subscription: null });
  });
  it('refuses a missing, wrong or forged key', async () => {
    const t = await join();
    for (const bad of [undefined, 'x', `${t.slice(0, -1)}${t.endsWith('0') ? '1' : '0'}`]) {
      expect((await call('GET', '/v1/me', bad)).status).toBe(401);
    }
  });
  it('limits how many installs one address makes in a day', async () => {
    for (let i = 0; i < 10; i++) await join('9.9.9.9');
    expect((await call('POST', '/v1/register', undefined, undefined, '9.9.9.9')).status).toBe(429);
    expect((await call('POST', '/v1/register', undefined, undefined, '8.8.8.8')).status).toBe(200);
  });
  it('forgets an install on request', async () => {
    const t = await join();
    await call('POST', '/v1/ai', t, ask());
    expect((await call('DELETE', '/v1/me', t)).status).toBe(200);
    expect((await call('GET', '/v1/me', t)).status).toBe(401);
    for (const q of ['usage', 'meetings', 'devices']) {
      expect((await env.DB.prepare(`SELECT COUNT(*) n FROM ${q}`).first<{ n: number }>())!.n).toBe(0);
    }
  });
});

describe('AI gateway', () => {
  it('passes the answer through and counts real tokens', async () => {
    const t = await join();
    const r = await call('POST', '/v1/ai', t, ask());
    expect(r.status).toBe(200);
    expect(r.data).toBe(sse());
    const u = await env.DB.prepare('SELECT * FROM usage').first<any>();
    expect(u.cost_micros).toBe(costMicros(DEFAULTS.model_report, { input: 10, write: 2000, read: 0, output: 1000 }));
    expect(u.minutes).toBe(30);
    expect((await env.DB.prepare('SELECT * FROM spend').first<any>()).cost_micros).toBe(u.cost_micros);
  });
  it('chooses the model itself and never forwards the customer key', async () => {
    const t = await join();
    await call('POST', '/v1/ai', t, ask({ model: 'claude-fable-5-2', fast: true, max_tokens: 999999 }));
    const c = calls.find((x) => x.url.includes('anthropic'))!;
    const body = JSON.parse(String(c.init!.body));
    expect(body.model).toBe('claude-sonnet-5-6');
    expect(body.max_tokens).toBe(64000);
    expect(body.fallbacks).toBe('default');
    const h = new Headers(c.init!.headers);
    expect(h.get('anthropic-beta')).toContain('server-side-fallback');
    expect(h.get('authorization')).toBe('Bearer k');
  });
  it('counts a meeting once, and only the added minutes when it grows', async () => {
    const t = await join();
    await Promise.all([0, 1, 2, 3].map((i) => call('POST', '/v1/ai', t, ask({ task: `part ${i}` }))));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(30);
    await call('POST', '/v1/ai', t, ask({ minutes: 45 }));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(45);
  });
  it('does not take a long transcript for a short meeting', async () => {
    const t = await join();
    await call('POST', '/v1/ai', t, ask({ user: 'x'.repeat(40_000), minutes: 1 }));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(20);
  });
  it('stops new meetings at the limit but still serves counted ones', async () => {
    const t = await join();
    await call('POST', '/v1/ai', t, ask({ minutes: 100 }));
    const next = await call('POST', '/v1/ai', t, ask({ meeting: 'b'.repeat(32) }));
    expect([next.status, next.data.error, next.data.plan]).toEqual([402, 'quota_reached', 'free']);
    expect((await call('POST', '/v1/ai', t, ask({ minutes: 100 }))).status).toBe(200);
  });
  it('stops at the cost limit even when no minutes are claimed', async () => {
    await set({ free_cost_usd: 0.05 });
    const t = await join();
    const answers = [];
    for (let i = 0; i < 6; i++) answers.push((await call('POST', '/v1/ai', t, ask({ meeting: '', minutes: 0 }))).status);
    expect(answers[0]).toBe(200);
    expect(answers.at(-1)).toBe(402);
    const u = await env.DB.prepare('SELECT * FROM usage').first<any>();
    expect(u.cost_micros).toBeLessThanOrEqual(50_000);
  });
  it('stops everyone at the daily cap, free customers first', async () => {
    await set({ daily_free_cost_usd: 0.025, daily_cost_usd: 1 });
    const free = await join();
    const paid = await join();
    play.tok1234567 = sub();
    await call('POST', '/v1/purchases/google', paid, { token: 'tok1234567' });
    expect((await call('POST', '/v1/ai', free, ask())).status).toBe(200);
    const stopped = await call('POST', '/v1/ai', free, ask({ meeting: 'c'.repeat(32) }));
    expect([stopped.status, stopped.data.error]).toEqual([503, 'daily_cap']);
    // Nothing is taken from the customer for a request that was not made.
    expect((await call('GET', '/v1/me', free)).data.minutes_used).toBe(30);
    expect((await call('POST', '/v1/ai', paid, ask())).status).toBe(200);
  });
  it('gives the minutes and the money back when the AI fails', async () => {
    const t = await join();
    aiAnswer = () => Response.json({ type: 'error', error: { type: 'overloaded_error', message: 'SECRET' } }, { status: 529 });
    const r = await call('POST', '/v1/ai', t, ask());
    expect([r.status, r.data.error]).toEqual([503, 'ai_busy']);
    expect(JSON.stringify(r.data)).not.toContain('SECRET');
    expect((await env.DB.prepare('SELECT minutes, cost_micros FROM usage').first<any>())).toEqual({ minutes: 0, cost_micros: 0 });
  });
  it('charges a broken-off answer by what was seen', () => {
    const u = new UsageReader();
    u.push(new TextEncoder().encode(sse(5000).split('event: message_delta')[0]!));
    expect(u.final().write).toBe(2000);
    expect(u.final().output).toBeGreaterThan(1);
  });
  it('can be paused for free customers only', async () => {
    await set({ ai_free_enabled: false });
    expect((await call('POST', '/v1/ai', await join(), ask())).data.error).toBe('ai_paused');
  });
  it('refuses malformed requests', async () => {
    const t = await join();
    for (const b of [{}, ask({ schema: 1 }), ask({ mode: 'max' }), ask({ minutes: -5 }), ask({ meeting: 'My meeting' })]) {
      expect((await call('POST', '/v1/ai', t, b)).status).toBe(400);
    }
  });
  it('stores nothing of the transcript', async () => {
    const t = await join();
    await call('POST', '/v1/ai', t, ask());
    for (const n of ['devices', 'purchases', 'usage', 'meetings', 'spend', 'daily', 'rate', 'settings', 'audit']) {
      expect(JSON.stringify((await env.DB.prepare(`SELECT * FROM ${n}`).all()).results)).not.toContain('SECRET');
    }
  });
});

describe('purchases', () => {
  const buy = (t: string, token: string) => call('POST', '/v1/purchases/google', t, { token });

  it('trusts Play, not the app', async () => {
    const t = await join();
    expect((await buy(t, 'made-up-token')).status).toBe(402);
    expect((await call('GET', '/v1/me', t)).data.plan).toBe('free');
  });
  it('opens Pro, acknowledges, and reports the end date', async () => {
    const t = await join();
    play.tok1234567 = sub();
    const { data } = await buy(t, 'tok1234567');
    expect(data).toMatchObject({ plan: 'pro', minutes_limit: 600, subscription: { state: 'active', auto_renew: true } });
    expect(data.resets_at).toBe(Date.UTC(2027, 1, 1));
    expect(calls.some((c) => c.url.includes(':acknowledge'))).toBe(true);
  });
  it('refuses a product of another app', async () => {
    play.tok1234567 = sub({}, { productId: 'other' });
    expect((await buy(await join(), 'tok1234567')).data.error).toBe('unknown_product');
  });
  it('keeps access after cancelling until the paid time ends', async () => {
    const t = await join();
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_CANCELED' });
    expect((await buy(t, 'tok1234567')).data.plan).toBe('pro');
    now += 31 * 864e5;
    play.tok1234567 = { ...play.tok1234567, subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' };
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'free', subscription: { state: 'expired' } });
  });
  it('keeps access in the grace period and stops it on hold', async () => {
    const t = await join();
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' });
    expect((await buy(t, 'tok1234567')).data.plan).toBe('pro');
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_ON_HOLD' });
    const data = btoa(JSON.stringify({ subscriptionNotification: { purchaseToken: 'tok1234567' } }));
    expect((await call('POST', '/v1/rtdn?key=rtdn', undefined, { message: { data } })).status).toBe(200);
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'free', subscription: { state: 'on_hold' } });
  });
  it('sees a renewal by itself when the old end has passed', async () => {
    const t = await join();
    play.tok1234567 = sub();
    await buy(t, 'tok1234567');
    now += 31 * 864e5;
    play.tok1234567 = sub();
    expect((await call('GET', '/v1/me', t)).data.plan).toBe('pro');
  });
  it('shares one allowance across devices and drops the sixth-oldest', async () => {
    play.tok1234567 = sub();
    const all: string[] = [];
    for (let i = 0; i < 6; i++) {
      const t = await join();
      all.push(t);
      now += 1000;
      await buy(t, 'tok1234567');
    }
    expect((await call('GET', '/v1/me', all[0])).data.plan).toBe('free');
    await call('POST', '/v1/ai', all[1], ask());
    expect((await call('GET', '/v1/me', all[5])).data).toMatchObject({ plan: 'pro', minutes_used: 30 });
  });
  it('keeps the usage when the plan is changed', async () => {
    const t = await join();
    play.tok1234567 = sub();
    await buy(t, 'tok1234567');
    await call('POST', '/v1/ai', t, ask());
    play.tok7654321 = sub({ linkedPurchaseToken: 'tok1234567' });
    expect((await buy(t, 'tok7654321')).data.minutes_used).toBe(30);
  });
  it('refuses notifications without the secret', async () => {
    expect((await call('POST', '/v1/rtdn?key=no', undefined, {})).status).toBe(401);
  });
  it('starts a new allowance each month', async () => {
    const t = await join();
    play.tok1234567 = sub();
    await buy(t, 'tok1234567');
    await call('POST', '/v1/ai', t, ask());
    now = Date.UTC(2027, 1, 1, 1);
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(0);
  });
});

describe('T-HUB', () => {
  it('needs a key', async () => {
    expect((await call('GET', '/v1/hub/metrics')).status).toBe(401);
    expect((await call('GET', '/v1/hub/metrics', await join())).status).toBe(401);
  });
  it('reports usage, cost and what renews, without anybody in it', async () => {
    const t = await join();
    play.tok1234567 = sub();
    await call('POST', '/v1/purchases/google', t, { token: 'tok1234567' });
    await call('POST', '/v1/ai', t, ask());
    await call('POST', '/v1/events', t, {
      events: [{ name: 'gss_paywall_view', key: 'quota' }, { name: 'gss_core_action', key: 'my secret meeting' }, { name: 'evil' }],
    });
    const { data } = await call('GET', '/v1/hub/metrics', 'auto-key');
    expect(data.app_code).toBe('A001');
    expect(data.days['2027-01-10']).toMatchObject({ installs: 1, active: 1, 'ai_requests.ok': 1, 'ai_minutes.pro': 30, 'gss_paywall_view.quota': 1 });
    expect(data.days['2027-01-10']).not.toHaveProperty('evil');
    expect(data.renewing).toEqual([{ period: 'monthly', currency: 'USD', n: 1, price_micros: 9990000 }]);
    expect(data.health).toEqual({ ai_key: true, play_access: true, play_notifications: true });
    const text = JSON.stringify(data);
    for (const s of ['tok1234567', t.split('.')[0]!, 'secret meeting', 'owner-key']) expect(text).not.toContain(s);
  });
  it('lets automation lower and switch off, never raise or switch on', async () => {
    expect((await set({ daily_cost_usd: 5 }, 'auto-key')).data.daily_cost_usd).toBe(5);
    expect((await set({ ai_free_enabled: false }, 'auto-key')).status).toBe(200);
    for (const p of [{ daily_cost_usd: 6 }, { ai_free_enabled: true }, { model_fast: 'claude-opus-5-6' }]) {
      expect((await set(p, 'auto-key')).status).toBe(403);
    }
    expect((await set({ ai_free_enabled: true, daily_cost_usd: 6 })).status).toBe(200);
    const log = (await call('GET', '/v1/hub/audit', 'owner-key')).data.entries;
    expect(log).toHaveLength(4);
  });
  it('refuses unknown settings and absurd values, all or nothing', async () => {
    for (const p of [{ nope: 1 }, { daily_cost_usd: 1e9 }, { pro_minutes: '1' }, { model_report: 'gpt' }, { pro_minutes: 700, nope: 1 }]) {
      expect((await set(p)).status).toBe(400);
    }
    expect((await call('GET', '/v1/hub/metrics', 'owner-key')).data.settings).toEqual(DEFAULTS);
  });
});

it('cleans up at night and closes subscriptions Play no longer knows', async () => {
  const t = await join();
  play.tok1234567 = sub();
  await call('POST', '/v1/purchases/google', t, { token: 'tok1234567' });
  await call('POST', '/v1/ai', t, ask());
  now += 91 * 864e5;
  play = {};
  await nightly(env, http, now);
  expect((await env.DB.prepare('SELECT COUNT(*) n FROM meetings').first<any>()).n).toBe(0);
  expect((await env.DB.prepare('SELECT state FROM purchases').first<any>()).state).toBe('expired');
  now += 400 * 864e5;
  await nightly(env, http, now);
  expect((await env.DB.prepare('SELECT COUNT(*) n FROM devices').first<any>()).n).toBe(0);
});
