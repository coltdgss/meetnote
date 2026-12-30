import { readFileSync } from 'node:fs';
import { generateKeyPairSync } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { getPlatformProxy } from 'wrangler';
import { costMicros, UsageReader } from '../src/ai';
import { DEFAULTS, type Env } from '../src/config';
import { type Cell, joinSmall } from '../src/habits';
import { handle, nightly } from '../src/index';

let platform: { dispose(): Promise<void> };
let env: Env;
let now: number;
let pending: Promise<unknown>[];
/** What the fake Play answers, by purchase token. */
let play: Record<string, Record<string, unknown>>;
let calls: { url: string; init?: RequestInit }[];
let aiAnswer: () => Response;
let consumeStatus = 200;
/** The speech service: its answer to a request for a key, and its log. */
let speechStatus = 201;
let speechLog: Record<string, unknown>[] = [];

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
  if (url.includes(':consume')) return new Response('', { status: consumeStatus });
  if (url.includes('/purchases/productsv2/tokens/')) {
    const p = play[decodeURIComponent(url.split('/tokens/')[1]!)];
    return p ? Response.json(p) : new Response('', { status: 404 });
  }
  if (url.includes('subscriptionsv2')) {
    const p = play[decodeURIComponent(url.split('/tokens/')[1]!)];
    return p ? Response.json(p) : new Response('', { status: 404 });
  }
  if (url.startsWith('https://api.anthropic.com')) return aiAnswer();
  if (url.includes('soniox.com/v1/auth/temporary-api-key')) {
    return Response.json({ api_key: 'temp-key', expires_at: 'x' }, { status: speechStatus });
  }
  if (url.includes('soniox.com/v1/usage-logs')) return Response.json({ usage_logs: speechLog, next_page_cursor: null });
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
/** An install with a subscription; [trial]: still in the free trial. */
async function member({ trial = false, token = 'tok1234567' } = {}) {
  const t = await join();
  play[token] = trial ? sub({}, { offerPhase: { freeTrial: {} }, expiryTime: new Date(now + 7 * 864e5).toISOString() }) : sub();
  await call('POST', '/v1/purchases/google', t, { token });
  return t;
}
const set = (patch: unknown, key = 'owner-key') => call('PATCH', '/v1/hub/settings', key, patch);

beforeAll(async () => {
  const proxy = await getPlatformProxy<Env>({ persist: false });
  platform = proxy;
  const { DB } = proxy.env;
  const sql = ['0001_init', '0002_improve', '0003_listen', '0004_debt']
    .map((f) => readFileSync(`migrations/${f}.sql`, 'utf8').replace(/--.*$/gm, ''))
    .join('\n');
  for (const q of sql.split(';')) if (q.trim()) await DB.prepare(q).run();
  env = {
    DB,
    PLAY_PACKAGE: 'com.gsslabs.meetnote',
    ANTHROPIC_API_KEY: 'k',
    SONIOX_API_KEY: 'real-speech-key',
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
  consumeStatus = 200;
  speechStatus = 201;
  speechLog = [];
  delete env.SONIOX_REGION;
  aiAnswer = () => new Response(sse(), { headers: { 'content-type': 'text/event-stream' } });
  for (const t of ['devices', 'purchases', 'usage', 'meetings', 'spend', 'daily', 'rate', 'settings', 'audit', 'reports', 'habits', 'packs', 'shared_words', 'word_fixes', 'ideas', 'listens', 'overruns']) {
    await env.DB.prepare(`DELETE FROM ${t}`).run();
  }
});

describe('installs', () => {
  it('gives an anonymous key and the free plan', async () => {
    const t = await join();
    const { data } = await call('GET', '/v1/me', t);
    expect(data).toMatchObject({ plan: 'free', minutes_limit: 0, minutes_used: 0, trial_minutes: 120, resets_at: null, subscription: null });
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
    const t = await member();
    await call('POST', '/v1/ai', t, ask());
    expect((await call('DELETE', '/v1/me', t)).status).toBe(200);
    expect((await call('GET', '/v1/me', t)).status).toBe(401);
    for (const q of ['meetings', 'devices']) {
      expect((await env.DB.prepare(`SELECT COUNT(*) n FROM ${q}`).first<{ n: number }>())!.n).toBe(0);
    }
  });
});

describe('AI gateway', () => {
  it('needs a subscription, and spends nothing without one', async () => {
    const t = await join();
    for (const b of [ask(), ask({ meeting: '', minutes: 0 })]) {
      const r = await call('POST', '/v1/ai', t, b);
      expect([r.status, r.data.error]).toEqual([402, 'subscription_required']);
    }
    expect(calls.some((c) => c.url.includes('anthropic'))).toBe(false);
  });
  it('gives the free trial its own smaller limit, then the full one', async () => {
    const t = await member({ trial: true });
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', minutes_limit: 120, resets_at: null });
    await call('POST', '/v1/ai', t, ask({ minutes: 130 }));
    const next = await call('POST', '/v1/ai', t, ask({ meeting: 'b'.repeat(32) }));
    expect([next.status, next.data.error]).toEqual([402, 'quota_reached']);
    now += 8 * 864e5;
    play.tok1234567 = sub();
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ minutes_limit: 600, minutes_used: 0 });
    expect((await call('POST', '/v1/ai', t, ask({ meeting: 'b'.repeat(32) }))).status).toBe(200);
  });
  it('keeps the trial limit while the first payment is failing', async () => {
    const t = await member({ trial: true });
    now += 8 * 864e5;
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' });
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', minutes_limit: 120 });
  });
  it('sends a shape or caches the transcript only when asked to', async () => {
    const t = await member();
    await call('POST', '/v1/ai', t, ask({ schema: undefined, task: 'part' }));
    await call('POST', '/v1/ai', t, ask({ cache: false }));
    const [shared, single] = calls
      .filter((c) => c.url.includes('anthropic'))
      .map((c) => JSON.parse(String(c.init!.body)));
    expect(shared.output_config).toEqual({ effort: 'medium' });
    expect(shared.messages[0].content[0].cache_control).toEqual({ type: 'ephemeral' });
    expect(single.output_config.format.type).toBe('json_schema');
    expect(single.messages[0].content[0].cache_control).toBeUndefined();
    const { data } = await call('GET', '/v1/hub/metrics', 'auto-key');
    expect(data.days['2027-01-10']).toMatchObject({ 'ai_tokens.cache_write': 4000, 'ai_tokens.cache_read': 0 });
  });
  it('passes the answer through and counts real tokens', async () => {
    const t = await member();
    const r = await call('POST', '/v1/ai', t, ask());
    expect(r.status).toBe(200);
    expect(r.data).toBe(sse());
    const u = await env.DB.prepare('SELECT * FROM usage').first<any>();
    expect(u.cost_micros).toBe(costMicros(DEFAULTS.model_report, { input: 10, write: 2000, read: 0, output: 1000 }));
    expect(u.minutes).toBe(30);
    expect((await env.DB.prepare('SELECT * FROM spend').first<any>()).cost_micros).toBe(u.cost_micros);
  });
  it('chooses the model itself and never forwards the customer key', async () => {
    const t = await member();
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
  it('uses the light model only while the Owner has switched the mix on', async () => {
    const t = await member();
    const models = async () => {
      calls = [];
      await call('POST', '/v1/ai', t, ask({ fast: true, part: 'details' }));
      await call('POST', '/v1/ai', t, ask({ part: 'exec' }));
      return calls.filter((c) => c.url.includes('anthropic')).map((c) => JSON.parse(String(c.init!.body)));
    };
    expect((await call('GET', '/v1/me', t)).data.flags.report_mix).toBe(false);
    expect((await models()).map((b) => b.model)).toEqual(['claude-sonnet-5-6', 'claude-sonnet-5-6']);
    expect((await set({ report_mix: true }, 'auto-key')).status).toBe(403);
    expect((await set({ report_mix: true })).status).toBe(200);
    // Off again costs more, so that is the Owner's too.
    expect((await set({ report_mix: false }, 'auto-key')).status).toBe(403);
    expect((await call('GET', '/v1/me', t)).data.flags.report_mix).toBe(true);
    const [light, main] = await models();
    expect(light.model).toBe('claude-haiku-5-5');
    // Haiku has no server-side fallback and refuses a request that has one.
    expect(light.fallbacks).toBeUndefined();
    expect(main.model).toBe('claude-sonnet-5-6');
    expect(main.fallbacks).toBe('default');
  });
  it('translates the second language with the light model once the Owner allows it', async () => {
    const t = await member();
    const models = async () => {
      calls = [];
      await call('POST', '/v1/ai', t, ask({ fast: true, part: 'second_language' }));
      await call('POST', '/v1/ai', t, ask({ part: 'second_language', redo: true }));
      await call('POST', '/v1/ai', t, ask({ fast: true, part: 'details' }));
      return calls
        .filter((c) => c.url.includes('anthropic'))
        .map((c) => JSON.parse(String(c.init!.body)).model);
    };
    const sonnet = 'claude-sonnet-5-6';
    expect((await call('GET', '/v1/me', t)).data.flags.report_translate).toBe(false);
    expect(await models()).toEqual([sonnet, sonnet, sonnet]);
    expect((await set({ report_translate: true }, 'auto-key')).status).toBe(403);
    expect((await set({ report_translate: true })).status).toBe(200);
    expect((await set({ report_translate: false }, 'auto-key')).status).toBe(403);
    expect((await call('GET', '/v1/me', t)).data.flags.report_translate).toBe(true);
    expect(await models()).toEqual(['claude-haiku-5-5', sonnet, sonnet]);
  });
  it('counts what each part costs with each model, under known names only', async () => {
    const t = await member();
    await set({ report_mix: true });
    await call('POST', '/v1/ai', t, ask({ fast: true, part: 'details' }));
    await call('POST', '/v1/ai', t, ask({ part: 'details', redo: true }));
    await call('POST', '/v1/ai', t, ask({ part: 'my secret' }));
    const { data } = await call('GET', '/v1/hub/metrics', 'owner-key');
    const used = { input: 10, write: 2000, read: 0, output: 1000 };
    expect(data.days['2027-01-10']).toMatchObject({
      'ai_part.details.claude-haiku-5-5.n': 1,
      'ai_part.details.claude-haiku-5-5.output': 1000,
      'ai_part.details.claude-haiku-5-5.cost_micros': costMicros('claude-haiku-5-5', used),
      'ai_part.details_redo.claude-sonnet-5-6.n': 1,
      'ai_part.other.claude-sonnet-5-6.n': 1,
    });
    expect(JSON.stringify(data)).not.toContain('my secret');
    // Written again or not, the meeting is counted once.
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(30);
  });
  it('prices Haiku by the length of the prompt', () => {
    const t = { input: 0, write: 100_000, read: 0, output: 1000 };
    expect(costMicros('claude-haiku-5-5', t)).toBe(13_000);
    expect(costMicros('claude-haiku-5-5', { ...t, read: 1 })).toBe(65_001);
    expect(costMicros('claude-sonnet-5-6', { ...t, read: 1 })).toBe(260_001);
  });
  it('counts a meeting once, and only the added minutes when it grows', async () => {
    const t = await member();
    await Promise.all([0, 1, 2, 3].map((i) => call('POST', '/v1/ai', t, ask({ task: `part ${i}` }))));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(30);
    await call('POST', '/v1/ai', t, ask({ minutes: 45 }));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(45);
  });
  it('does not take a long transcript for a short meeting', async () => {
    const t = await member();
    await call('POST', '/v1/ai', t, ask({ user: 'x'.repeat(40_000), minutes: 1 }));
    expect((await call('GET', '/v1/me', t)).data.minutes_used).toBe(20);
  });
  it('stops new meetings at the limit but still serves counted ones', async () => {
    const t = await member();
    await call('POST', '/v1/ai', t, ask({ minutes: 610 }));
    const next = await call('POST', '/v1/ai', t, ask({ meeting: 'b'.repeat(32) }));
    expect([next.status, next.data.error, next.data.plan]).toEqual([402, 'quota_reached', 'pro']);
    expect((await call('POST', '/v1/ai', t, ask({ minutes: 610 }))).status).toBe(200);
  });
  it('stops at the cost limit even when no minutes are claimed', async () => {
    await set({ pro_cost_usd: 0.05 });
    const t = await member();
    const answers = [];
    for (let i = 0; i < 6; i++) answers.push((await call('POST', '/v1/ai', t, ask({ meeting: '', minutes: 0 }))).status);
    expect(answers[0]).toBe(200);
    expect(answers.at(-1)).toBe(402);
    const u = await env.DB.prepare('SELECT * FROM usage').first<any>();
    expect(u.cost_micros).toBeLessThanOrEqual(50_000);
  });
  it('stops everyone at the daily cap, trials first', async () => {
    await set({ daily_trial_cost_usd: 0.025, daily_cost_usd: 1 });
    const free = await member({ trial: true });
    const paid = await member({ token: 'tok-of-payer' });
    expect((await call('POST', '/v1/ai', free, ask())).status).toBe(200);
    const stopped = await call('POST', '/v1/ai', free, ask({ meeting: 'c'.repeat(32) }));
    expect([stopped.status, stopped.data.error]).toEqual([503, 'daily_cap']);
    // Nothing is taken from the customer for a request that was not made.
    expect((await call('GET', '/v1/me', free)).data.minutes_used).toBe(30);
    expect((await call('POST', '/v1/ai', paid, ask())).status).toBe(200);
  });
  it('gives the minutes and the money back when the AI fails', async () => {
    const t = await member();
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
  it('can be paused for trials only', async () => {
    await set({ ai_trial_enabled: false });
    expect((await call('POST', '/v1/ai', await member({ trial: true }), ask())).data.error).toBe('ai_paused');
  });
  it('refuses malformed requests', async () => {
    const t = await member();
    for (const b of [{}, ask({ schema: 1 }), ask({ mode: 'max' }), ask({ minutes: -5 }), ask({ meeting: 'My meeting' })]) {
      expect((await call('POST', '/v1/ai', t, b)).status).toBe(400);
    }
  });
  it('stores nothing of the transcript', async () => {
    const t = await member();
    await call('POST', '/v1/ai', t, ask());
    for (const n of ['devices', 'purchases', 'usage', 'meetings', 'spend', 'daily', 'rate', 'settings', 'audit', 'reports']) {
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
  it('sees by itself that a failed payment was put right', async () => {
    const t = await join();
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' });
    await buy(t, 'tok1234567');
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', subscription: { state: 'in_grace_period' } });
    play.tok1234567 = sub();
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', subscription: { state: 'active' } });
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
  it('sells plus with the short report, written by the light model', async () => {
    const t = await join();
    play.tok1234567 = sub({}, { productId: 'meetnote_plus' });
    const { data } = await buy(t, 'tok1234567');
    expect(data).toMatchObject({
      plan: 'plus',
      minutes_limit: DEFAULTS.plus_minutes,
      subscription: { product: 'meetnote_plus' },
      flags: { live_notes: false },
    });
    for (const part of ['exec', 'logic', 'timeline']) {
      const r = await call('POST', '/v1/ai', t, ask({ part }));
      expect([r.status, r.data.error]).toEqual([402, 'premium_required']);
    }
    expect(calls.some((c) => c.url.includes('anthropic'))).toBe(false);
    for (const over of [{ part: 'summary' }, { part: 'details', redo: true }]) {
      expect((await call('POST', '/v1/ai', t, ask(over))).status).toBe(200);
    }
    const models = calls.filter((c) => c.url.includes('anthropic')).map((c) => JSON.parse(String(c.init!.body)).model);
    expect(models).toEqual([DEFAULTS.model_mix, DEFAULTS.model_mix]);
    await set({ plus_minutes: 30 });
    const over = await call('POST', '/v1/ai', t, ask({ meeting: 'b'.repeat(32) }));
    expect([over.status, over.data.error]).toEqual([402, 'quota_reached']);
  });
  it('opens the whole report at once on an upgrade, and keeps the usage', async () => {
    const t = await join();
    play.tok1234567 = sub({}, { productId: 'meetnote_plus' });
    await buy(t, 'tok1234567');
    await call('POST', '/v1/ai', t, ask());
    play.tok7654321 = sub({ linkedPurchaseToken: 'tok1234567' });
    expect((await buy(t, 'tok7654321')).data).toMatchObject({ plan: 'pro', minutes_used: 30 });
    expect((await call('POST', '/v1/ai', t, ask({ part: 'exec' }))).status).toBe(200);
  });
  it('ends the launch price at its date or its last customer, by itself', async () => {
    const t = await join();
    const launch = async () => (await call('GET', '/v1/me', t)).data.launch;
    expect(await launch()).toBeNull();
    const until = now + 30 * 864e5;
    // Only the Owner starts it.
    expect((await set({ launch_until: until, launch_customers: 2 }, 'auto-key')).status).toBe(403);
    await set({ launch_until: until, launch_customers: 2 });
    expect(await launch()).toEqual({ until, customers: 2 });
    play.tok1111111 = sub();
    play.tok2222222 = sub({ testPurchase: {} });
    await buy(await join(), 'tok1111111');
    await buy(await join(), 'tok2222222');
    expect(await launch()).not.toBeNull();
    play.tok3333333 = sub({}, { productId: 'meetnote_plus' });
    await buy(await join(), 'tok3333333');
    expect(await launch()).toBeNull();
    await set({ launch_customers: 9 });
    expect(await launch()).not.toBeNull();
    now = until;
    expect(await launch()).toBeNull();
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
    expect(data.health).toEqual({ ai_key: true, speech_key: true, play_access: true, play_notifications: true });
    const text = JSON.stringify(data);
    for (const s of ['tok1234567', t.split('.')[0]!, 'secret meeting', 'owner-key']) expect(text).not.toContain(s);
  });
  it('lets automation lower and switch off, never raise or switch on', async () => {
    expect((await set({ daily_cost_usd: 5 }, 'auto-key')).data.daily_cost_usd).toBe(5);
    expect((await set({ ai_trial_enabled: false }, 'auto-key')).status).toBe(200);
    for (const p of [{ daily_cost_usd: 6 }, { ai_trial_enabled: true }, { model_fast: 'claude-opus-5-6' }]) {
      expect((await set(p, 'auto-key')).status).toBe(403);
    }
    expect((await set({ ai_trial_enabled: true, daily_cost_usd: 6 })).status).toBe(200);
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

describe('reports of AI content', () => {
  const bad = { reason: 'offensive', place: 'answer', note: ' rude ', text: 'x'.repeat(5000) };
  it('keeps what the customer sent, not who, and needs no subscription', async () => {
    const t = await join();
    const { status, data } = await call('POST', '/v1/reports', t, bad);
    expect(status).toBe(200);
    const { reports } = (await call('GET', '/v1/hub/reports', 'owner-key')).data;
    expect(reports).toEqual([{ id: data.id, day: '2027-01-10', reason: 'offensive', place: 'answer', note: 'rude', text: 'x'.repeat(4000) }]);
    expect(JSON.stringify(reports)).not.toContain(t.split('.')[0]);
    expect((await call('GET', '/v1/hub/metrics', 'auto-key')).data.days['2027-01-10']['ai_reports.offensive']).toBe(1);
  });
  it('shows them to the Owner only', async () => {
    expect((await call('GET', '/v1/hub/reports', 'auto-key')).status).toBe(403);
    expect((await call('GET', '/v1/hub/reports', await join())).status).toBe(401);
    expect((await call('POST', '/v1/reports', undefined, bad)).status).toBe(401);
  });
  it('refuses unknown reasons and floods', async () => {
    const t = await join();
    expect((await call('POST', '/v1/reports', t, { ...bad, reason: 'x' })).status).toBe(400);
    expect((await call('POST', '/v1/reports', t, { ...bad, place: 1 })).status).toBe(400);
    for (let i = 0; i < 18; i++) await call('POST', '/v1/reports', t, bad);
    expect((await call('POST', '/v1/reports', t, bad)).status).toBe(429);
  });
  it('deletes them after 180 days', async () => {
    await call('POST', '/v1/reports', await join(), bad);
    now += 180 * 864e5;
    await nightly(env, http, now);
    expect((await call('GET', '/v1/hub/reports', 'owner-key')).data.reports).toHaveLength(1);
    now += 864e5;
    await nightly(env, http, now);
    expect((await call('GET', '/v1/hub/reports', 'owner-key')).data.reports).toHaveLength(0);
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

describe('subscription history', () => {
  const row = () => env.DB.prepare('SELECT * FROM purchases').first<any>();
  const iso = (ms: number) => new Date(ms).toISOString();
  const rtdn = (token: string) =>
    call('POST', '/v1/rtdn?key=rtdn', undefined, { message: { data: btoa(JSON.stringify({ subscriptionNotification: { purchaseToken: token } })) } });
  const user = (at: number, survey: object) => ({
    subscriptionState: 'SUBSCRIPTION_STATE_CANCELED',
    canceledStateContext: { userInitiatedCancellation: { cancelTime: iso(at), cancelSurveyResult: survey } },
  });

  it('keeps when the trial and the first payment began, and the country', async () => {
    const start = now;
    const base = { startTime: iso(start), regionCode: 'JP' };
    const t = await join();
    play.tok1234567 = sub(base, { offerPhase: { freeTrial: {} }, expiryTime: iso(start + 7 * 864e5) });
    await call('POST', '/v1/purchases/google', t, { token: 'tok1234567' });
    expect(await row()).toMatchObject({ trial_at: start, paid_at: null, cancel_at: null, country: 'JP' });
    now = start + 7 * 864e5 + 3.6e6;
    play.tok1234567 = sub(base);
    await rtdn('tok1234567');
    now += 31 * 864e5;
    await rtdn('tok1234567');
    expect(await row()).toMatchObject({ trial_at: start, paid_at: start + 7 * 864e5 });
  });
  it('does not take a failing first payment for a payment', async () => {
    await member({ trial: true });
    const states = ['IN_GRACE_PERIOD', 'ON_HOLD', 'EXPIRED'];
    for (const s of states) {
      now += 8 * 864e5;
      play.tok1234567 = sub({ subscriptionState: `SUBSCRIPTION_STATE_${s}`, ...(s === 'EXPIRED' ? { canceledStateContext: { systemInitiatedCancellation: {} } } : {}) });
      await rtdn('tok1234567');
      expect((await row()).paid_at).toBeNull();
    }
    expect(await row()).toMatchObject({ cancel_by: 'system', cancel_reason: null });
    expect((await row()).cancel_at).toBeGreaterThan(0);
    play.tok1234567 = sub();
    await rtdn('tok1234567');
    expect(await row()).toMatchObject({ paid_at: now, cancel_at: null, cancel_by: null });
  });
  it('keeps the survey choice but never what the customer typed', async () => {
    await member();
    play.tok1234567 = sub(user(now - 5000, { reason: 'CANCEL_SURVEY_REASON_OTHERS', reasonUserInput: 'MY-WORDS' }));
    await rtdn('tok1234567');
    expect(await row()).toMatchObject({ cancel_at: now - 5000, cancel_by: 'user', cancel_reason: 'others' });
    expect(JSON.stringify(await row())).not.toContain('MY-WORDS');
  });
  it('is not confused by late news about a replaced purchase', async () => {
    const t = await member();
    play.tok7654321 = sub({ linkedPurchaseToken: 'tok1234567' });
    await call('POST', '/v1/purchases/google', t, { token: 'tok7654321' });
    const gone = { subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED', canceledStateContext: { replacementCancellation: {} } };
    play.tok1234567 = sub(gone);
    play.tokunknown = sub(gone);
    for (const token of ['tok1234567', 'tokunknown']) expect((await rtdn(token)).status).toBe(200);
    const { results } = await env.DB.prepare('SELECT token, state FROM purchases').all();
    expect(results).toEqual([{ token: 'tok7654321', state: 'active' }]);
  });
});

describe('habit groups', () => {
  const D = 864e5;
  const cell = (over: Partial<Cell>): Cell => ({ start_week: '2027-01-04', plan: 'monthly', country: 'US', habit: 'steady', n: 1, ...over });
  const total = (cells: Cell[]) => cells.reduce((n, c) => n + c.n, 0);
  /** [n] subscribers who started [age] days ago and met on those days ago. */
  async function people(n: number, name: string, age: number, met: number[], over: Record<string, unknown> = {}) {
    const p = { state: 'active', cancel_at: null, test: 0, ...over };
    for (let i = 0; i < n; i++) {
      const id = `${name}${i}`;
      await env.DB.batch([
        env.DB
          .prepare(
            `INSERT INTO purchases(id,token,product,plan,state,expires_at,auto_renew,trial,test,period,checked_at,trial_at,cancel_at,country)
             VALUES(?1,?1,'meetnote_pro','pro',?2,?3,1,0,?4,'monthly',0,?5,?6,'US')`,
          )
          .bind(id, p.state, now + 30 * D, p.test, now - age * D, p.cancel_at),
        ...met.map((d) =>
          env.DB.prepare('INSERT INTO meetings VALUES(?,?,30,?)').bind(`p:${id}`, `m${d}`, new Date(now - d * D).toISOString().slice(0, 10)),
        ),
      ]);
    }
  }
  const rows = async () => (await call('GET', '/v1/hub/metrics', 'auto-key')).data.habits as (Cell & { day: string })[];

  it('joins small groups and counts everybody once', () => {
    const many = [cell({ n: 12 }), cell({ country: 'JP', n: 6 }), cell({ country: 'GB', n: 5 }), cell({ habit: 'gone', n: 3 })];
    const out = joinSmall(many);
    expect(out).toContainEqual(cell({ n: 12 }));
    expect(total(out)).toBe(26);
    expect(out.every((c) => c.n >= 10)).toBe(true);
    expect(joinSmall([cell({ n: 9 })])).toEqual([]);
    expect(joinSmall([])).toEqual([]);
    // Pseudo-random mixes: nobody lost, nobody in a small group.
    for (let seed = 1; seed < 60; seed++) {
      let x = seed;
      const r = (k: number) => (x = (x * 48271) % 2147483647) % k;
      const mix = Array.from({ length: 1 + r(40) }, () =>
        cell({ start_week: ['2027-01-04', '2027-01-11', '2027-02-01'][r(3)], country: ['US', 'JP', 'DE'][r(3)], habit: ['new', 'light', 'gone'][r(3)], n: 1 + r(12) }),
      );
      const joined = joinSmall(mix);
      expect(joined.every((c) => c.n >= 10)).toBe(true);
      expect(total(joined)).toBe(total(mix) >= 10 ? total(mix) : 0);
    }
  });
  it('sorts subscribers by their own rhythm', async () => {
    await people(10, 'new', 7, []);
    await people(11, 'steady', 50, [1, 8, 15]);
    await people(12, 'light', 50, [3, 20]);
    await people(13, 'cooling', 50, [16, 18, 20]);
    // Once a month is this customer's habit: 20 quiet days mean nothing.
    await people(14, 'monthly', 85, [20, 50, 80]);
    await people(15, 'silent', 85, [61, 70]);
    await people(16, 'left', 50, [1, 8, 15], { cancel_at: now - D });
    await people(17, 'never', 50, []);
    await people(20, 'tester', 50, [1], { test: 1 });
    await nightly(env, http, now);
    const by: Record<string, number> = {};
    for (const c of await rows()) by[c.habit] = (by[c.habit] ?? 0) + c.n;
    expect(by).toEqual({ new: 10, steady: 11, light: 26, cooling: 30, gone: 31 });
    expect((await rows())[0]).toMatchObject({ day: '2027-01-10', plan: 'monthly', country: 'US' });
    const kept = JSON.stringify((await env.DB.prepare('SELECT * FROM habits').all()).results);
    for (const s of ['steady0', 'left0', 'p:']) expect(kept).not.toContain(s);
  });
  it('stores nothing about fewer than 10 people, and one night per week', async () => {
    await people(9, 'a', 50, [1]);
    await nightly(env, http, now);
    expect(await rows()).toEqual([]);
    await people(1, 'b', 50, [1]);
    // Sunday 10 January, then Monday to Wednesday of the next week.
    for (let i = 0; i < 4; i++, now += D) await nightly(env, http, now);
    expect([...new Set((await rows()).map((c) => c.day))]).toEqual(['2027-01-10', '2027-01-13']);
    expect(total(await rows())).toBe(20);
  });
  it('counts before the old meetings are deleted', async () => {
    await people(10, 'a', 120, [91]);
    await nightly(env, http, now);
    expect(await rows()).toMatchObject([{ habit: 'gone', n: 10 }]);
    expect((await env.DB.prepare('SELECT COUNT(*) n FROM meetings').first<any>()).n).toBe(0);
  });
});

describe('extra minutes', () => {
  const DAY = 864e5;
  const pack = ({ minutes = 300, state = 'PURCHASED', consumed = false, at = now } = {}) => ({
    productLineItem: [
      {
        productId: `meetnote_minutes_${minutes}`,
        productOfferDetails: {
          consumptionState: consumed ? 'CONSUMPTION_STATE_CONSUMED' : 'CONSUMPTION_STATE_YET_TO_BE_CONSUMED',
        },
      },
    ],
    purchaseStateContext: { purchaseState: state },
    purchaseCompletionTime: new Date(at).toISOString(),
    regionCode: 'JP',
  });
  const buyPack = (t: string, token = 'pack-token-1', product = 'meetnote_minutes_300') =>
    call('POST', '/v1/purchases/google', t, { token, product });
  beforeEach(() => set({ pack_sales_enabled: true }));
  const meeting = (c: string, minutes: number) => ask({ meeting: c.repeat(32), minutes });
  const consumed = () => calls.filter((c) => c.url.includes(':consume')).length;

  it('adds a pack once, and tells Play so another can be bought', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    const { data } = await buyPack(t);
    expect(data).toMatchObject({ minutes_limit: 600, minutes_used: 0, extra_minutes: 300, flags: { packs: true } });
    expect(data.extra_expires_at).toBe(now + 180 * DAY);
    expect((await buyPack(t)).data.extra_minutes).toBe(300);
    expect(consumed()).toBe(1);
    play['pack-token-2'] = pack();
    expect((await buyPack(t, 'pack-token-2')).data.extra_minutes).toBe(600);
  });
  it('is not on sale until the Owner says so', async () => {
    await set({ pack_sales_enabled: false });
    expect((await call('GET', '/v1/me', await member())).data.flags.packs).toBe(false);
    expect(DEFAULTS.pack_sales_enabled).toBe(false);
    expect((await set({ pack_sales_enabled: true }, 'auto-key')).status).toBe(403);
  });
  it('adds the minutes and the cost limit of the pack Play names', async () => {
    const t = await member();
    for (const minutes of [60, 120, 300]) {
      play[`pack-token-${minutes}`] = pack({ minutes });
      // The app may claim another pack: the smaller one was paid for.
      await buyPack(t, `pack-token-${minutes}`, 'meetnote_minutes_300');
    }
    const { results } = await env.DB.prepare('SELECT minutes, cost_usd FROM packs ORDER BY minutes').all();
    expect(results).toEqual([
      { minutes: 60, cost_usd: 0.6 },
      { minutes: 120, cost_usd: 1.2 },
      { minutes: 300, cost_usd: 3 },
    ]);
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({
      extra_minutes: 480,
      packs: { meetnote_minutes_60: 60, meetnote_minutes_120: 120, meetnote_minutes_300: 300 },
    });
    expect(calls.filter((c) => c.url.includes('/products/meetnote_minutes_60/tokens/pack-token-60:consume'))).toHaveLength(1);
    const days = (await call('GET', '/v1/hub/metrics', 'owner-key')).data.days['2027-01-10'];
    expect(days).toMatchObject({ 'pack_bought.meetnote_minutes_60': 1, 'pack_bought.meetnote_minutes_120': 1 });
    play['pack-token-x'] = pack({ minutes: 999 });
    expect((await buyPack(t, 'pack-token-x')).data.error).toBe('purchase_not_found');
  });
  it('uses the month first, then the pack that ends first', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    play['pack-token-2'] = pack({ at: now - 5 * DAY });
    await buyPack(t);
    await buyPack(t, 'pack-token-2');
    await call('POST', '/v1/ai', t, meeting('a', 600));
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ minutes_used: 600, extra_minutes: 600 });
    await call('POST', '/v1/ai', t, meeting('b', 100));
    // Redoing a report costs no minutes.
    await call('POST', '/v1/ai', t, meeting('b', 100));
    const { data } = await call('GET', '/v1/me', t);
    expect(data).toMatchObject({ minutes_used: 600, extra_minutes: 500, extra_expires_at: now + 175 * DAY });
    await call('POST', '/v1/ai', t, meeting('c', 200));
    await call('POST', '/v1/ai', t, meeting('d', 300));
    expect((await call('GET', '/v1/me', t)).data.extra_minutes).toBe(0);
    expect((await call('POST', '/v1/ai', t, meeting('e', 1))).data.error).toBe('quota_reached');
  });
  it('takes the cost from the pack too, and stops at its cap', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    await buyPack(t);
    await call('POST', '/v1/ai', t, meeting('a', 600));
    await call('POST', '/v1/ai', t, meeting('b', 10));
    const u = await env.DB.prepare("SELECT cost_micros FROM usage WHERE period='pack'").first<{ cost_micros: number }>();
    expect(u!.cost_micros).toBe(costMicros('claude-sonnet-5-6', { input: 10, write: 2000, read: 0, output: 1000 }));
    await env.DB.prepare("UPDATE usage SET cost_micros=3000000 WHERE period='pack'").run();
    expect((await call('GET', '/v1/me', t)).data.extra_minutes).toBe(0);
    expect((await call('POST', '/v1/ai', t, meeting('c', 10))).status).toBe(402);
  });
  it('goes on with the pack when the cost of the month is used up', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    await buyPack(t);
    await call('POST', '/v1/ai', t, meeting('a', 100));
    await env.DB.prepare("UPDATE usage SET cost_micros=3000000 WHERE period<>'pack'").run();
    expect((await call('POST', '/v1/ai', t, meeting('b', 40))).status).toBe(200);
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ minutes_used: 600, extra_minutes: 260 });
    // Not counted against the month as well.
    const m = await env.DB.prepare("SELECT minutes FROM usage WHERE period<>'pack'").first<{ minutes: number }>();
    expect(m!.minutes).toBe(100);
  });
  it('shows no minutes when the cost left is too small for a report', async () => {
    const t = await member();
    await call('POST', '/v1/ai', t, meeting('a', 100));
    const at = async (usd: number) => {
      await env.DB.prepare('UPDATE usage SET cost_micros=?').bind(usd * 1e6).run();
      return (await call('GET', '/v1/me', t)).data.minutes_used;
    };
    expect(await at(2.8)).toBe(100);
    expect(await at(2.9)).toBe(600);
  });
  it('gives the minutes back when the AI fails', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    await buyPack(t);
    await call('POST', '/v1/ai', t, meeting('a', 600));
    aiAnswer = () => Response.json({ type: 'error', error: { type: 'invalid_request_error', message: 'x' } }, { status: 400 });
    expect((await call('POST', '/v1/ai', t, meeting('b', 50))).status).toBe(502);
    expect((await call('GET', '/v1/me', t)).data.extra_minutes).toBe(300);
  });
  it('sells nothing without Pro, unpaid, cancelled or used before', async () => {
    play['pack-token-1'] = pack();
    const free = await join();
    expect((await buyPack(free)).data.error).toBe('subscription_required');
    const t = await member();
    for (const [over, error] of [
      [{ state: 'PENDING' }, 'purchase_not_active'],
      [{ state: 'CANCELLED' }, 'purchase_used'],
      [{ consumed: true }, 'purchase_used'],
    ] as const) {
      play['pack-token-1'] = pack(over);
      expect((await buyPack(t)).data.error).toBe(error);
    }
    expect((await buyPack(t, 'unknown-token')).data.error).toBe('purchase_not_found');
    expect(consumed()).toBe(0);
    expect((await call('GET', '/v1/me', t)).data.extra_minutes).toBe(0);
  });
  it('keeps to the limit of the free trial', async () => {
    const t = await member({ trial: true });
    play['pack-token-1'] = pack();
    expect((await buyPack(t)).data).toMatchObject({ extra_minutes: 300, flags: { packs: false } });
    await call('POST', '/v1/ai', t, meeting('a', 120));
    expect((await call('POST', '/v1/ai', t, meeting('b', 10))).data.error).toBe('quota_reached');
  });
  it('ends after 180 days, and at once when refunded', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    play['pack-token-2'] = pack();
    await buyPack(t);
    await buyPack(t, 'pack-token-2');
    const data = btoa(JSON.stringify({ voidedPurchaseNotification: { purchaseToken: 'pack-token-1', productType: 2 } }));
    for (let i = 0; i < 2; i++) await call('POST', '/v1/rtdn?key=rtdn', undefined, { message: { data } });
    expect((await call('GET', '/v1/me', t)).data.extra_minutes).toBe(300);
    const days = (await call('GET', '/v1/hub/metrics', 'owner-key')).data.days['2027-01-10'];
    expect(days).toMatchObject({ 'pack_bought.meetnote_minutes_300': 2, 'pack_refunded.meetnote_minutes_300': 1 });
    now += 180 * DAY;
    play.tok1234567 = sub();
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', extra_minutes: 0 });
  });
  it('waits while there is no Pro and moves to a new subscription', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    await buyPack(t);
    now += 31 * DAY;
    play.tok1234567 = { ...play.tok1234567, subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' };
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'free', extra_minutes: 300 });
    expect((await call('POST', '/v1/ai', t, meeting('a', 10))).data.error).toBe('subscription_required');
    play.another12345 = sub();
    const { data } = await call('POST', '/v1/purchases/google', t, { token: 'another12345' });
    expect(data).toMatchObject({ plan: 'pro', extra_minutes: 300 });
  });
  it('does not take a pack away from a subscription that still runs', async () => {
    const a = await member();
    play['pack-token-1'] = pack();
    await buyPack(a);
    play.another12345 = sub();
    await call('POST', '/v1/purchases/google', a, { token: 'another12345' });
    const b = await join();
    expect((await call('POST', '/v1/purchases/google', b, { token: 'tok1234567' })).data.extra_minutes).toBe(300);
    // Nor add it a second time for somebody else.
    expect((await buyPack(a)).data.extra_minutes).toBe(0);
  });
  it('tells Play again at night when it could not be reached', async () => {
    const t = await member();
    play['pack-token-1'] = pack();
    consumeStatus = 500;
    expect((await buyPack(t)).data.extra_minutes).toBe(300);
    consumeStatus = 200;
    await nightly(env, http, now);
    await nightly(env, http, now);
    expect(consumed()).toBe(2);
  });
});

describe('sharing to improve the app', () => {
  const id = (c: string) => c.repeat(32);
  const share = (t: string, over: Record<string, unknown> = {}) =>
    call('POST', '/v1/improve', t, {
      sharer: id('a'),
      agreed_on: '2027-01-09',
      terms: 1,
      words: [{ lang: 'vi', wrong: 'hộp đồng', right: 'hợp đồng' }],
      ratings: [],
      ...over,
    });
  const owner = () => call('GET', '/v1/hub/improve', 'owner-key');

  it('shows a correction once three people made it, and sends it to all when accepted', async () => {
    const t = await join();
    for (const c of ['a', 'a', 'b']) expect((await share(t, { sharer: id(c) })).status).toBe(200);
    expect((await owner()).data.proposed).toEqual([]);
    await share(t, { sharer: id('c') });
    expect((await owner()).data.proposed).toEqual([{ lang: 'vi', wrong: 'hộp đồng', right: 'hợp đồng', people: 3 }]);
    expect((await call('GET', '/v1/words', t)).data).toEqual({ fixes: {} });

    const word = { lang: 'vi', wrong: 'hộp đồng', right: 'hợp đồng' };
    expect((await call('PATCH', '/v1/hub/words', 'auto-key', { ...word, active: true })).status).toBe(403);
    await call('PATCH', '/v1/hub/words', 'owner-key', { ...word, active: true });
    expect((await call('GET', '/v1/words', t)).data).toEqual({ fixes: { vi: { 'hộp đồng': 'hợp đồng' } } });
    expect((await owner()).data.proposed).toEqual([]);
    await call('PATCH', '/v1/hub/words', 'owner-key', { ...word, active: false });
    expect((await call('GET', '/v1/words', t)).data).toEqual({ fixes: {} });
    expect((await call('GET', '/v1/hub/audit', 'owner-key')).data.entries).toHaveLength(2);
  });
  it('keeps when and to what they agreed, not the install or the number the app sent', async () => {
    const t = await join();
    await share(t);
    const row = await env.DB.prepare('SELECT * FROM shared_words').first<Record<string, unknown>>();
    expect(row).toMatchObject({ agreed_on: '2027-01-09', terms: 1, day: '2027-01-10' });
    for (const s of [t.split('.')[0]!, id('a')]) expect(JSON.stringify(row)).not.toContain(s);
  });
  it('refuses a request without the consent, and drops what may identify somebody', async () => {
    const t = await join();
    for (const over of [{ agreed_on: undefined }, { terms: undefined }, { sharer: 'me' }, { words: 'x' }, { words: Array(51).fill({}) }]) {
      expect((await share(t, over)).status).toBe(400);
    }
    const right = 'hợp đồng';
    const bad = [
      { lang: 'vi', wrong: 'số 0901', right },
      { lang: 'vi', wrong: 'a@b', right },
      { lang: 'vi', wrong: 'x'.repeat(60), right },
      { lang: 'vi', wrong: 'một câu dài hơn sáu từ rồi', right },
      { lang: '../', wrong: 'hộp', right },
      null,
    ];
    expect((await share(t, { words: bad })).data.words).toBe(0);
    expect((await env.DB.prepare('SELECT COUNT(*) AS n FROM shared_words').first<any>()).n).toBe(0);
  });
  it('counts ratings as totals only', async () => {
    const t = await join();
    await share(t, { words: [], ratings: [{ lang: 'ja', result: 'missed' }, { lang: 'ja', result: 'evil' }] });
    const { data } = await call('GET', '/v1/hub/metrics', 'auto-key');
    expect(data.days['2027-01-10']['transcript_rating.ja.missed']).toBe(1);
    expect(JSON.stringify(data)).not.toContain('evil');
  });
  it('takes everything back on request, and deletes it after a year', async () => {
    const t = await join();
    await share(t);
    await share(t, { sharer: id('b') });
    await call('POST', '/v1/improve/forget', t, { sharer: id('a') });
    const left = async () => (await env.DB.prepare('SELECT COUNT(*) AS n FROM shared_words').first<any>()).n;
    expect(await left()).toBe(1);
    await call('POST', '/v1/ideas', t, { topic: 'other', text: 'x' });
    now += 366 * 864e5;
    await nightly(env, http, now);
    expect(await left()).toBe(0);
    expect((await owner()).data.ideas).toEqual([]);
  });
  it('takes suggestions, for the Owner only', async () => {
    const t = await join();
    const r = await call('POST', '/v1/ideas', t, { topic: 'report', text: ' Thêm mẫu biên bản ' });
    expect((await owner()).data.ideas).toEqual([{ id: r.data.id, day: '2027-01-10', topic: 'report', text: 'Thêm mẫu biên bản' }]);
    expect((await call('GET', '/v1/hub/improve', 'auto-key')).status).toBe(403);
    for (const b of [{ topic: 'x', text: 'y' }, { topic: 'other', text: ' ' }]) {
      expect((await call('POST', '/v1/ideas', t, b)).status).toBe(400);
    }
  });
});

describe('online transcription', () => {
  const M = 'b'.repeat(32);
  const open = (t: string, over: Record<string, unknown> = {}) =>
    call('POST', '/v1/listen', t, { meeting: M, seconds: 0, translate: true, ...over });
  const tick = (t: string, id: string, over: Record<string, unknown> = {}) =>
    call('POST', '/v1/listen/tick', t, { id, ...over });
  const used = async (t: string) => (await call('GET', '/v1/me', t)).data.minutes_used;
  const plus = async () => {
    const t = await join();
    play.plus123456 = sub({}, { productId: 'meetnote_plus' });
    await call('POST', '/v1/purchases/google', t, { token: 'plus123456' });
    return t;
  };

  it('gives a key for one connection of limited length, never the real one', async () => {
    const t = await member();
    const r = await open(t);
    expect(r.status).toBe(200);
    expect(r.data).toMatchObject({ key: 'temp-key', host: 'stt-rt.soniox.com', max_seconds: 240 * 60 });
    expect(JSON.stringify(r.data)).not.toContain('real-speech-key');
    const c = calls.find((x) => x.url.includes('temporary-api-key'))!;
    expect(c.url).toBe('https://api.soniox.com/v1/auth/temporary-api-key');
    expect(JSON.parse(String(c.init!.body))).toEqual({
      usage_type: 'transcribe_websocket',
      expires_in_seconds: 60,
      single_use: true,
      max_session_duration_seconds: 240 * 60,
      client_reference_id: r.data.id,
    });
  });
  it('is the same for Plus and Premium, and not there without a plan', async () => {
    const p = await plus();
    const q = await member();
    expect((await call('GET', '/v1/me', p)).data.listen).toEqual((await call('GET', '/v1/me', q)).data.listen);
    expect((await open(p)).status).toBe(200);
    const free = await join();
    expect((await call('GET', '/v1/me', free)).data.listen.on).toBe(false);
    expect(await open(free)).toMatchObject({ status: 402, data: { error: 'subscription_required' } });
  });
  it('uses the region of the project', async () => {
    const t = await member();
    env.SONIOX_REGION = 'jp';
    expect((await open(t)).data.host).toBe('stt-rt.jp.soniox.com');
    expect(calls.at(-1)!.url).toContain('https://api.jp.soniox.com/');
  });
  it('counts every minute of a meeting once, with the report', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 600, seconds: 600 });
    expect(await used(t)).toBe(10);
    // The connection was lost; the device heard a part.
    const next = (await open(t, { seconds: 900 })).data;
    await tick(t, next.id, { heard: 900, seconds: 1800, done: true });
    await tick(t, next.id, { heard: 900, seconds: 1800, done: true });
    expect(await used(t)).toBe(30);
    await call('POST', '/v1/ai', t, ask({ meeting: M, minutes: 30 }));
    expect(await used(t)).toBe(30);
  });
  it('lets a meeting go 60 minutes past the allowance, and starts no new one', async () => {
    const t = await member();
    await set({ pro_minutes: 30 });
    const r = await open(t);
    expect(r.data.max_seconds).toBe(90 * 60);
    expect((await tick(t, r.data.id, { heard: 3600, seconds: 3600 })).data).toEqual({ left: 0, over: 30 });
    expect((await open(t, { seconds: 3600 })).data.max_seconds).toBe(30 * 60);
    expect(await open(t, { meeting: 'c'.repeat(32) })).toMatchObject({ status: 402, data: { error: 'quota_reached' } });
    // Past the end it is refused, and what the device hears then is not counted.
    expect(await open(t, { seconds: 5 * 3600 })).toMatchObject({ status: 402, data: { error: 'quota_reached' } });
    const u = await env.DB.prepare("SELECT minutes FROM usage WHERE owner LIKE 'p:%'").first<{ minutes: number }>();
    expect(u!.minutes).toBe(90);
    // The report of that meeting is still written.
    expect((await call('POST', '/v1/ai', t, ask({ meeting: M, minutes: 300 }))).status).toBe(200);
  });
  it('takes the minutes past the allowance off the next month, once', async () => {
    const t = await member();
    await set({ pro_minutes: 100 });
    const month = async () => {
      const { data } = await call('GET', '/v1/me', t);
      return [data.minutes_limit, data.minutes_used, data.debt_minutes, data.owed_minutes, data.listen.left];
    };
    play.tok1234567 = sub({}, { expiryTime: new Date(now + 90 * 864e5).toISOString() });
    await call('POST', '/v1/purchases/google', t, { token: 'tok1234567' });
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 7800, seconds: 7800 });
    expect(await month()).toEqual([100, 100, 0, 30, 0]);
    // A longer meeting owes no more than the minutes it was allowed.
    await tick(t, id, { heard: 14_400, seconds: 14_400, done: true });
    expect(await month()).toEqual([100, 100, 0, 60, 0]);

    now = Date.UTC(2027, 1, 3, 12);
    expect(await month()).toEqual([40, 0, 60, 0, 40]);
    const feb = (await open(t, { meeting: 'c'.repeat(32) })).data;
    expect(feb.max_seconds).toBe(100 * 60);
    await tick(t, feb.id, { heard: 3000, seconds: 3000, done: true });
    expect(await month()).toEqual([40, 40, 60, 10, 0]);
    // Reports keep to the same shorter month.
    expect((await call('POST', '/v1/ai', t, ask({ meeting: 'd'.repeat(32), minutes: 5 }))).data.error).toBe('quota_reached');

    now = Date.UTC(2027, 2, 3, 12);
    expect(await month()).toEqual([90, 0, 10, 0, 90]);
  });
  it('takes what the trial went over off the first paid month', async () => {
    const t = await member({ trial: true });
    await set({ trial_minutes: 30 });
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 3000, seconds: 3000, done: true });
    const me = async () => (await call('GET', '/v1/me', t)).data;
    expect(await me()).toMatchObject({ minutes_limit: 30, debt_minutes: 0, owed_minutes: 20 });
    play.tok1234567 = sub();
    await call('POST', '/v1/purchases/google', t, { token: 'tok1234567' });
    expect(await me()).toMatchObject({ minutes_limit: DEFAULTS.pro_minutes - 20, debt_minutes: 20, owed_minutes: 0 });
  });
  it('takes what is owed along to a new subscription, and asks nothing without one', async () => {
    const t = await member();
    await set({ pro_minutes: 30 });
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 2400, seconds: 2400, done: true });
    now += 40 * 864e5;
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' }, { expiryTime: new Date(now - 1000).toISOString() });
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'free', debt_minutes: 0, owed_minutes: 0 });
    play.tok7654321 = sub();
    await call('POST', '/v1/purchases/google', t, { token: 'tok7654321' });
    expect((await call('GET', '/v1/me', t)).data).toMatchObject({ plan: 'pro', minutes_limit: 20, debt_minutes: 10 });
  });
  it('does not take a report of an imported recording for a debt', async () => {
    const t = await member();
    await set({ pro_minutes: 30 });
    expect((await call('POST', '/v1/ai', t, ask({ minutes: 50 }))).status).toBe(200);
    expect((await call('GET', '/v1/me', t)).data.owed_minutes).toBe(0);
  });
  it('keeps the plan a meeting began with until its end', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    now += 60_000;
    play.tok1234567 = sub({ subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' }, { expiryTime: new Date(now - 1000).toISOString() });
    await env.DB.prepare('UPDATE purchases SET expires_at=?').bind(now - 1000).run();
    expect((await call('GET', '/v1/me', t)).data.plan).toBe('free');
    expect((await tick(t, id, { heard: 60, seconds: 60 })).status).toBe(200);
    expect((await open(t, { seconds: 60 })).status).toBe(200);
    expect((await open(t, { meeting: 'c'.repeat(32) })).status).toBe(402);
    now += 25 * 3_600_000;
    expect((await open(t)).status).toBe(402);
  });
  it('hears a part again once, free of minutes', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 300, seconds: 1200, done: true });
    const again = { from: 300, to: 900 };
    const a = await open(t, { seconds: 1200, again });
    expect(a.data.max_seconds).toBe(780);
    // It failed: another try is fine.
    await tick(t, a.data.id, { heard: 20, done: true });
    const b = await open(t, { seconds: 1200, again });
    await tick(t, b.data.id, { heard: 610, done: true, ok: true });
    expect(await open(t, { seconds: 1200, again })).toMatchObject({ status: 409, data: { error: 'heard_again_before' } });
    expect((await open(t, { seconds: 1200, again: { from: 850, to: 1000 } })).status).toBe(409);
    expect((await open(t, { seconds: 1200, again: { from: 900, to: 1000 } })).status).toBe(200);
    expect(await used(t)).toBe(20);
    // Not a part of a meeting it never heard, nor past its end.
    expect((await open(t, { meeting: 'c'.repeat(32), again })).status).toBe(400);
    expect((await open(t, { seconds: 1200, again: { from: 0, to: 9000 } })).status).toBe(400);
  });
  it('uses the month first, then the extra minutes', async () => {
    const t = await member();
    await set({ pro_minutes: 10 });
    const p = await env.DB.prepare('SELECT id FROM purchases').first<{ id: string }>();
    await env.DB
      .prepare("INSERT INTO packs VALUES('k1','tk','meetnote_minutes_60',?,60,1,?,?,1,0,0,NULL)")
      .bind(p!.id, now, now + 864e5)
      .run();
    const r = await open(t);
    expect(r.data.max_seconds).toBe(130 * 60);
    await tick(t, r.data.id, { heard: 1800, seconds: 1800 });
    const me = (await call('GET', '/v1/me', t)).data;
    expect([me.minutes_used, me.extra_minutes]).toEqual([10, 40]);
  });
  it('stops at the switch and at the daily cap, apart from the AI', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    await set({ daily_listen_cost_usd: 0.1 });
    await tick(t, id, { heard: 3600, seconds: 3600 });
    expect(await open(t, { seconds: 3600 })).toMatchObject({ status: 503, data: { error: 'daily_cap' } });
    const { today } = (await call('GET', '/v1/hub/metrics', 'owner-key')).data;
    expect(today).toMatchObject({ ai_cost_usd: 0, listen_cost_usd: 0.18, listen_cost_cap_usd: 0.1 });
    await set({ daily_cost_usd: 0.17 });
    expect((await call('POST', '/v1/ai', t, ask({ meeting: M, minutes: 60, max_tokens: 100 }))).status).toBe(200);
    await set({ daily_listen_cost_usd: 20, listen_enabled: false });
    expect((await call('GET', '/v1/me', t)).data.listen.on).toBe(false);
    expect(await open(t)).toMatchObject({ status: 503, data: { error: 'listen_paused' } });
  });
  it('says so while no key is set, or when the service refuses', async () => {
    const t = await member();
    speechStatus = 401;
    expect(await open(t)).toMatchObject({ status: 503, data: { error: 'listen_unavailable' } });
    const key = env.SONIOX_API_KEY;
    delete env.SONIOX_API_KEY;
    expect((await call('GET', '/v1/me', t)).data.listen.on).toBe(false);
    expect(await open(t)).toMatchObject({ status: 503, data: { error: 'listen_not_configured' } });
    env.SONIOX_API_KEY = key;
  });
  it('limits how many meetings run at once', async () => {
    const t = await member();
    for (const x of 'cdef') expect((await open(t, { meeting: x.repeat(32) })).status).toBe(200);
    expect((await open(t)).status).toBe(429);
    now += 13 * 60_000;
    expect((await open(t)).status).toBe(200);
  });
  it('does not let one install report for another', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    expect((await tick(await join(), id, { heard: 5 })).status).toBe(404);
  });
  it('checks at night what was really heard', async () => {
    const t = await member();
    const { id } = (await open(t)).data;
    await tick(t, id, { heard: 60, seconds: 60, done: true });
    const honest = (await open(t, { meeting: 'c'.repeat(32) })).data.id;
    await tick(t, honest, { heard: 1800, seconds: 1800, done: true });
    speechLog = [
      { client_reference_id: id, input_audio_duration_ms: 7_200_000, cost_usd: '0.36' },
      { client_reference_id: honest, input_audio_duration_ms: 1_980_000, cost_usd: '0.099' },
      { client_reference_id: null, input_audio_duration_ms: 1000 },
    ];
    await nightly(env, http, now);
    expect(await used(t)).toBe(150);
    await nightly(env, http, now);
    expect(await used(t)).toBe(150);
    const { days } = (await call('GET', '/v1/hub/metrics', 'owner-key')).data;
    expect(days['2027-01-10']).toMatchObject({ listen_cost_micros: 459_000, listen_unreported: 1 });
  });
  it('refuses malformed requests', async () => {
    const t = await member();
    for (const b of [{ meeting: 'x' }, { seconds: -1 }, { seconds: 1e9 }, { again: { from: 5, to: 5 } }]) {
      expect((await open(t, b)).status).toBe(400);
    }
    expect((await tick(t, 'nope')).status).toBe(404);
  });
});
