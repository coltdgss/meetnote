import type { Account } from './account';
import type { Env } from './config';
import { allow, count, HttpError } from './util';

/// Keeps machines out: AI and scraping bots that say who they are, and
/// installs that work faster than a person can.

/** Where the rules are published, and what a refused bot is given to read.
 *  Written by tool/legal_pages.py. */
const RULES = '/ai.txt';

/** AI crawlers, AI agents and scraping tools, by the name they send
 *  (github.com/ai-robots-txt/ai.robots.txt, December 2026). Search engines,
 *  link previews, Google Play and screen readers are not among them.
 *  public/robots.txt names the same ones. */
const BOTS =
  /\b(ai2bot|aihitbot|amazonbot|amzn-(searchbot|user)|amazonbuyforme|andibot|anthropic-ai|apify|awario|azureai-searchbot|bedrockbot|brightbot|bytespider|ccbot|chatglm-spider|chatgpt|claude-?(agent|bot|code|searchbot|user|web)|cloudflare-autorag|cloudvertexbot|google-cloudvertexbot|cohere|cotoyogi|crawl4ai|crawlspace|deepseekbot|devin|diffbot|doubaobot|duckassistbot|erniebot|exabot|exasearchbot|exauser|facebookbot|firecrawl|friendlycrawler|gemini-deep-research|google-(agent|gemini|notebooklm)|googleagent|gptbot|grok|httrack|hunyuan|iaskbot|iaskspider|icc-crawler|imagesiftbot|img2dataset|kangaroo bot|kimi|laion|linerbot|linkupbot|manus-user|meta-external(agent|fetcher)|meta-webindexer|minimaxagent|mistralai|moonshotbot|notebooklm|novaact|oai-(searchbot|adsbot)|omgili|omgilibot|openai|pangubot|panscient|perplexity|petalbot|phindbot|qwenbot|scrapy|semrushbot-(ocob|swa)|tavilybot|tiktokspider|timpibot|tongyibot|velenpublicwebcrawler|webzio|wrtnbot|xai|yiyanbot|youbot)/i;

/** What every bot may read: the rules themselves. */
const OPEN = /^\/(robots\.txt|ai\.txt|terms(\.html)?|privacy(\.html)?|\.well-known\/tdmrep\.json)$/;

const HEADERS = {
  // Two ways of saying the same, both still drafts; tdmrep is the W3C
  // group's form of the opt-out in article 4 of EU directive 2019/790.
  'content-usage': 'train-ai=n, ai-use=n',
  'tdm-reservation': '1',
  'x-robots-tag': 'noai, noimageai',
};

/** Adds the rules to an answer, for programs that read only headers. */
export function withRules(res: Response, url: URL): Response {
  const out = new Response(res.body, res);
  for (const [k, v] of Object.entries(HEADERS)) out.headers.set(k, v);
  out.headers.set('tdm-policy', `${url.origin}/terms.html`);
  out.headers.append('link', `<${url.origin}${RULES}>; rel="terms-of-service"`);
  out.headers.set('x-content-type-options', 'nosniff');
  // No other site may show these pages inside its own.
  out.headers.set('content-security-policy', "frame-ancestors 'none'");
  return out;
}

/** The answer for a bot that is not allowed here, or null. */
export async function refuseBot(req: Request, env: Env, url: URL): Promise<Response | null> {
  if (OPEN.test(url.pathname) || !BOTS.test(req.headers.get('user-agent') ?? '')) return null;
  const rules = await env.ASSETS?.fetch(`${url.origin}${RULES}`);
  return new Response(rules?.ok ? await rules.text() : 'Automated access and use by AI are not permitted.\n', {
    status: 403,
    headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' },
  });
}

/** Starting values. The Owner sets others with the secret GUARD_LIMITS,
 *  so that the ones in use are written nowhere. */
const LIMITS = { per_minute: 200, pause_minutes: 30 };

function limitsOf(env: Env): typeof LIMITS {
  try {
    const own = JSON.parse(env.GUARD_LIMITS ?? '{}') as Record<string, unknown>;
    const n = (k: keyof typeof LIMITS) => (Number(own[k]) > 0 ? Number(own[k]) : LIMITS[k]);
    return { per_minute: n('per_minute'), pause_minutes: n('pause_minutes') };
  } catch {
    console.error('GUARD_LIMITS is not JSON');
    return LIMITS;
  }
}

const block = (db: D1Database, owner: string, until: number) =>
  db
    .prepare('INSERT INTO blocks(owner,until) VALUES(?1,?2) ON CONFLICT(owner) DO UPDATE SET until=MAX(until,?2)')
    .bind(owner, until);

/** Stops an account that is paused, and pauses one that asks faster than a
 *  person using the app can. */
export async function guardAccount(env: Env, now: number, a: Account): Promise<void> {
  const paused = await env.DB
    .prepare('SELECT 1 FROM blocks WHERE owner IN (?,?) AND until>?')
    .bind(a.owner, `d:${a.device}`, now)
    .first();
  if (paused) throw new HttpError(429, 'slow_down');
  const l = limitsOf(env);
  if (await allow(env.DB, now, `min:${Math.floor(now / 60_000)}:${a.device}`, l.per_minute)) return;
  await env.DB.batch([block(env.DB, a.owner, now + l.pause_minutes * 60_000), count(env.DB, now, 'paused')]);
  throw new HttpError(429, 'slow_down');
}

/** The code the app shows on its own pages. It is on every screenshot of
 *  them, so a leaked one tells which install it came from. */
export const installCode = (device: string): string =>
  `${device.slice(0, 4)}-${device.slice(4, 8)}`.toUpperCase();

/** The Owner pauses the install with [code] for [hours]; 0 ends the pause. */
export async function blockCode(env: Env, now: number, body: Record<string, unknown>) {
  const code = String(body.code ?? '').replace('-', '').toLowerCase();
  const hours = Number(body.hours);
  if (!/^[0-9a-f]{8}$/.test(code) || !Number.isFinite(hours) || hours < 0 || hours > 24 * 366) {
    throw new HttpError(400, 'bad_request');
  }
  const found = await env.DB
    .prepare('SELECT id, purchase_id FROM devices WHERE substr(id,1,8)=? LIMIT 2')
    .bind(code)
    .all<{ id: string; purchase_id: string | null }>();
  const d = found.results[0];
  if (!d) throw new HttpError(404, 'not_found');
  if (found.results.length > 1) throw new HttpError(409, 'not_unique');
  const owners = [`d:${d.id}`, ...(d.purchase_id ? [`p:${d.purchase_id}`] : [])];
  await env.DB.batch([
    ...owners.map((o) => env.DB.prepare('DELETE FROM blocks WHERE owner=?').bind(o)),
    ...(hours > 0 ? owners.map((o) => block(env.DB, o, now + hours * 3.6e6)) : []),
    env.DB
      .prepare('INSERT INTO audit(at,actor,key,old,new) VALUES(?,?,?,?,?)')
      .bind(now, 'owner', 'block', null, JSON.stringify({ code: installCode(d.id), hours })),
  ]);
  return { ok: true };
}
