import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { generateKeyPairSync } from 'node:crypto';
import { getPlatformProxy } from 'wrangler';
import type { Env } from '../src/config';
import { handle } from '../src/index';

/// The real server on this computer, for the comparison: a fresh database, a
/// pretend subscription, and real calls to Claude. With FAKE=1 Claude is
/// pretended too, to try the tools without a key.

const fake = process.env.FAKE === '1';
const key = process.env.ANTHROPIC_API_KEY;
if (!fake && !key) {
  console.error('Set ANTHROPIC_API_KEY, or FAKE=1 to try the tools without Claude.');
  process.exit(1);
}
const PORT = Number(process.env.PORT ?? 8799);
const TOKEN = 'compare-purchase';

const { privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});
const { env: bindings, dispose } = await getPlatformProxy<Env>({ persist: false });
const sql = readFileSync('migrations/0001_init.sql', 'utf8').replace(/--.*$/gm, '');
for (const q of sql.split(';')) if (q.trim()) await bindings.DB.prepare(q).run();
const env: Env = {
  DB: bindings.DB,
  PLAY_PACKAGE: 'com.gsslabs.meetnote',
  ANTHROPIC_API_KEY: key ?? 'fake',
  GOOGLE_SERVICE_ACCOUNT: JSON.stringify({ client_email: 'compare@localhost', private_key: privateKey }),
  HUB_OWNER_TOKEN: 'compare',
};

/** The smallest answer that has the shape of [schema]. */
function sample(schema: any): unknown {
  switch (schema?.type) {
    case 'object':
      return Object.fromEntries(Object.entries(schema.properties ?? {}).map(([k, v]) => [k, sample(v)]));
    case 'array':
      return [sample(schema.items)];
    case 'integer':
    case 'number':
      return 1;
    case 'boolean':
      return true;
    default:
      return schema?.enum?.[0] ?? 'pretend text';
  }
}

/** An answer without a shape is refused by the app, which then asks again
 *  with the schema: that one is filled in. */
function fakeClaude(body: any): Response {
  const schema = body.output_config?.format?.schema;
  const text = schema ? JSON.stringify(sample(schema)) : 'No shape given.';
  const events = [
    {
      type: 'message_start',
      message: { content: [], usage: { input_tokens: 10, cache_creation_input_tokens: 5000, output_tokens: 1 } },
    },
    { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } },
    { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text } },
    { type: 'content_block_stop', index: 0 },
    { type: 'message_delta', delta: { stop_reason: 'end_turn' }, usage: { output_tokens: 500 } },
    { type: 'message_stop' },
  ];
  return new Response(events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join(''), {
    headers: { 'content-type': 'text/event-stream' },
  });
}

/** Google is never called. Claude is, unless pretended. */
const http = (async (input: RequestInfo | URL, init?: RequestInit) => {
  const url = String(input instanceof Request ? input.url : input);
  if (url.startsWith('https://oauth2.googleapis.com')) return Response.json({ access_token: 'g', expires_in: 3600 });
  if (url.includes(':acknowledge')) return new Response('');
  if (url.includes('subscriptionsv2')) {
    return Response.json({
      subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
      acknowledgementState: 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED',
      lineItems: [
        {
          productId: 'meetnote_pro',
          expiryTime: new Date(Date.now() + 30 * 864e5).toISOString(),
          autoRenewingPlan: { autoRenewEnabled: true },
          offerDetails: { basePlanId: 'monthly' },
        },
      ],
    });
  }
  if (!url.startsWith('https://api.anthropic.com')) throw new Error(`unexpected ${new URL(url).host}`);
  return fake ? fakeClaude(JSON.parse(String(init?.body))) : fetch(input, init);
}) as typeof fetch;

const serve = (r: Request) => handle(r, env, { http, now: Date.now, waitUntil: (p) => void p.catch(() => {}) });

const server = createServer(async (req, res) => {
  try {
    const chunks: Buffer[] = [];
    for await (const c of req) chunks.push(c as Buffer);
    const headers = new Headers({ 'cf-connecting-ip': '127.0.0.1' });
    for (const k of ['authorization', 'content-type']) if (req.headers[k]) headers.set(k, String(req.headers[k]));
    const make = (path: string, body?: string, h = headers) =>
      new Request(`http://localhost${path}`, { method: req.method, headers: h, body });
    const out = await serve(make(req.url!, chunks.length ? Buffer.concat(chunks).toString() : undefined));
    if (req.url === '/v1/register' && out.ok) {
      // The install gets a subscription at once.
      const { token } = (await out.clone().json()) as { token: string };
      const h = new Headers({ 'cf-connecting-ip': '127.0.0.1', authorization: `Bearer ${token}` });
      const bought = await serve(
        make('/v1/purchases/google', JSON.stringify({ token: TOKEN, product: 'meetnote_pro' }), h),
      );
      if (!bought.ok) throw new Error(`no subscription: ${await bought.text()}`);
    }
    res.writeHead(out.status, Object.fromEntries(out.headers));
    if (out.body) for await (const c of out.body as any) res.write(c);
    res.end();
  } catch (e) {
    console.error(e);
    if (!res.headersSent) res.writeHead(500);
    res.end();
  }
});
// Only this computer can reach it.
server.listen(PORT, '127.0.0.1', () => console.log(`ready on ${PORT}${fake ? ' (pretend Claude)' : ''}`));
for (const s of ['SIGINT', 'SIGTERM'] as const) process.on(s, () => void dispose().finally(() => process.exit(0)));
