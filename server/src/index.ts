import { authenticate, claimPurchase, entitled, expire, forget, me, register, savePurchase } from './account';
import { handleAi } from './ai';
import { type Env, loadSettings, PACKS } from './config';
import { checkApp, proveApp, requireApp } from './appcheck';
import { type Fetch, fetchVoided } from './google';
import { blockCode, guardAccount, refuseBot, withRules } from './guard';
import { saveHabits } from './habits';
import { auditLog, changeSettings, hubRole, metrics } from './hub';
import { decideWord, forgetShared, IMPROVE_DAYS, improvements, saveIdea, saveShared, wordFixes } from './improve';
import { allowListen, openListen, settleListens, tickListen } from './listen';
import { claimPack, consumeLate, refundPack } from './packs';
import { listReports, REPORT_DAYS, saveReport } from './reports';
import { allow, count, dayOf, HttpError, json, readJson, sameSecret } from './util';

/** Events of the shared catalogue (gss-core/gic/events.yaml) that this app
 *  sends, with the one parameter each may carry. */
const EVENTS: Record<string, RegExp> = {
  gss_app_ready: /^$/,
  gss_onboarding_done: /^$/,
  gss_core_action: /^meeting_processed$/,
  gss_feature_use: /^A001-FN-\d{3}$/,
  gss_paywall_view: /^(quota|settings|report|ready|speakers)$/,
};

export interface Deps {
  http: Fetch;
  now: () => number;
  waitUntil: (p: Promise<unknown>) => void;
}

export async function handle(req: Request, env: Env, deps: Deps): Promise<Response> {
  const url = new URL(req.url);
  return withRules((await refuseBot(req, env, url)) ?? (await answer(req, env, deps, url)), url);
}

async function answer(req: Request, env: Env, deps: Deps, url: URL): Promise<Response> {
  const now = deps.now();
  const { http } = deps;
  const route = `${req.method} ${url.pathname}`;
  try {
    switch (route) {
      case 'GET /v1/health':
        return json({ ok: true });
      case 'POST /v1/register': {
        const ip = req.headers.get('cf-connecting-ip') ?? 'unknown';
        const s = await loadSettings(env.DB);
        const appOk = await checkApp(env, http, now, req.body ? await readJson(req, 30_000) : {});
        return json({ token: await register(env, s, now, ip, appOk) });
      }
      case 'POST /v1/rtdn':
        return await notified(req, env, http, now, url);
      case 'GET /v1/hub/metrics':
        await hubRole(env, req);
        return json(await metrics(env, now, url));
      case 'GET /v1/hub/audit':
        await hubRole(env, req);
        return json(await auditLog(env));
      case 'GET /v1/hub/reports':
        // May hold what a customer wrote: not for automation.
        if ((await hubRole(env, req)) !== 'owner') throw new HttpError(403, 'owner_only');
        return json(await listReports(env));
      case 'GET /v1/hub/improve':
        if ((await hubRole(env, req)) !== 'owner') throw new HttpError(403, 'owner_only');
        return json(await improvements(env));
      case 'PATCH /v1/hub/words':
        if ((await hubRole(env, req)) !== 'owner') throw new HttpError(403, 'owner_only');
        return json(await decideWord(env, now, await readJson(req, 10_000)));
      case 'POST /v1/hub/block':
        if ((await hubRole(env, req)) !== 'owner') throw new HttpError(403, 'owner_only');
        return json(await blockCode(env, now, await readJson(req, 1000)));
      case 'PATCH /v1/hub/settings': {
        const role = await hubRole(env, req);
        return json(await changeSettings(env, now, role, await readJson(req, 10_000)));
      }
    }
    if (!url.pathname.startsWith('/v1/')) {
      return env.ASSETS ? env.ASSETS.fetch(req as never) as unknown as Response : json({ error: 'not_found' }, 404);
    }

    const a = await authenticate(env, http, now, req);
    // Deleting one's own data always works.
    if (route !== 'DELETE /v1/me') await guardAccount(env, now, a);
    const s = await loadSettings(env.DB);
    switch (route) {
      case 'GET /v1/me':
        return json(await me(env, s, now, a));
      case 'DELETE /v1/me':
        await forget(env, a);
        return json({ ok: true });
      case 'POST /v1/purchases/google': {
        if (!(await allow(env.DB, now, `buy:${a.device}`, 60))) throw new HttpError(429, 'slow_down');
        const { token, product } = await readJson(req, 10_000);
        if (typeof token !== 'string' || token.length < 10) throw new HttpError(400, 'bad_request');
        if (typeof product === 'string' && Object.hasOwn(PACKS, product)) await claimPack(env, http, s, now, a, token);
        else await claimPurchase(env, http, s, now, a.device, token, typeof product === 'string' ? product : undefined);
        return json(await me(env, s, now, await authenticate(env, http, now, req)));
      }
      case 'POST /v1/check':
        if (!(await allow(env.DB, now, `chkapp:${a.device}`, 10))) throw new HttpError(429, 'slow_down');
        return json(await proveApp(env, http, now, a, await readJson(req, 30_000)));
      case 'POST /v1/ai':
        requireApp(env, now, a);
        return await handleAi(env, http, s, now, a, await readJson(req, 6_000_000), deps.waitUntil);
      case 'POST /v1/listen':
        requireApp(env, now, a);
        if (!(await allowListen(env, now, a))) throw new HttpError(429, 'slow_down');
        return json(await openListen(env, http, s, now, a, await readJson(req, 2000)));
      case 'POST /v1/listen/tick':
        return json(await tickListen(env, s, now, a, await readJson(req, 2000)));
      case 'POST /v1/reports':
        if (!(await allow(env.DB, now, `rep:${a.device}`, 20))) throw new HttpError(429, 'slow_down');
        return json(await saveReport(env, now, await readJson(req, 40_000)));
      case 'POST /v1/ideas':
        if (!(await allow(env.DB, now, `idea:${a.device}`, 10))) throw new HttpError(429, 'slow_down');
        return json(await saveIdea(env, now, await readJson(req, 20_000)));
      case 'POST /v1/improve':
        if (!(await allow(env.DB, now, `imp:${a.device}`, 30))) throw new HttpError(429, 'slow_down');
        return json(await saveShared(env, now, await readJson(req, 30_000)));
      case 'POST /v1/improve/forget':
        return json(await forgetShared(env, await readJson(req, 1000)));
      case 'GET /v1/words':
        return json(await wordFixes(env));
      case 'POST /v1/events': {
        if (!(await allow(env.DB, now, `ev:${a.device}`, 100))) throw new HttpError(429, 'slow_down');
        const { events } = await readJson(req, 10_000);
        if (!Array.isArray(events) || events.length > 50) throw new HttpError(400, 'bad_request');
        const good = (events as { name?: string; key?: string }[]).filter(
          (e) => typeof e?.name === 'string' && EVENTS[e.name]?.test(e.key ?? ''),
        );
        if (good.length) await env.DB.batch(good.map((e) => count(env.DB, now, e.name!, e.key ?? '')));
        return json({ counted: good.length });
      }
    }
    return json({ error: 'not_found' }, 404);
  } catch (e) {
    if (e instanceof HttpError) return json({ error: e.code, ...e.extra }, e.status);
    console.error('unexpected', e instanceof Error ? e.name : 'error', route);
    return json({ error: 'server_error' }, 500);
  }
}

/** Play tells that a purchase changed. For a subscription only a hint: Play
 *  is asked for the facts. A refund of extra minutes is taken at its word,
 *  because Play has nothing more to say about a consumed purchase. */
async function notified(req: Request, env: Env, http: Fetch, now: number, url: URL): Promise<Response> {
  if (!(await sameSecret(url.searchParams.get('key') ?? '', env.RTDN_SECRET))) {
    throw new HttpError(401, 'unauthorized');
  }
  const { message } = (await readJson(req, 100_000)) as { message?: { data?: string } };
  let token: string | undefined;
  let voided: string | undefined;
  try {
    const d = JSON.parse(atob(message?.data ?? '')) as {
      subscriptionNotification?: { purchaseToken?: string };
      voidedPurchaseNotification?: { purchaseToken?: string };
    };
    voided = d.voidedPurchaseNotification?.purchaseToken;
    token = d.subscriptionNotification?.purchaseToken ?? voided;
  } catch {
    // Not ours to retry: answer OK so Pub/Sub drops it.
  }
  if (voided && (await refundPack(env, now, voided))) return json({ ok: true });
  if (token) {
    try {
      const p = await savePurchase(env, http, now, token);
      await count(env.DB, now, 'subscription', p.state).run();
    } catch (e) {
      // Play is down: an error makes Pub/Sub send it again.
      if (e instanceof HttpError && e.status !== 402) throw e;
    }
  }
  return json({ ok: true });
}

/** Ends what was paid back. The notice of it can get lost, and a plan bought
 *  for a year would run on to its end. */
async function takeBack(env: Env, http: Fetch, now: number): Promise<void> {
  if (!env.GOOGLE_SERVICE_ACCOUNT) return;
  for (const token of await fetchVoided(env, http, now, now - 7 * 86_400_000)) {
    if (await refundPack(env, now, token)) continue;
    const known = await env.DB
      .prepare("SELECT id FROM purchases WHERE token=? AND state<>'expired' AND checked_at<?")
      .bind(token, now - 3_600_000)
      .first();
    if (!known) continue;
    try {
      const p = await savePurchase(env, http, now, token);
      // One payment given back and the plan left running, on purpose or not.
      if (entitled(p, now)) await count(env.DB, now, 'refund_still_active').run();
    } catch (e) {
      if (!(e instanceof HttpError)) throw e;
      if (e.status === 402) await expire(env.DB, token).run();
    }
  }
}

/** Once a day: drop what is no longer needed, re-check what should have renewed. */
export async function nightly(env: Env, http: Fetch, now: number): Promise<void> {
  // Before the meetings it counts are deleted, which happens in any case.
  try {
    await saveHabits(env.DB, now);
  } catch (e) {
    console.error('habits', e instanceof Error ? e.message : 'error');
  }
  try {
    await settleListens(env, http, await loadSettings(env.DB), now);
  } catch (e) {
    console.error('listens', e instanceof Error ? e.message : 'error');
  }
  try {
    await takeBack(env, http, now);
  } catch (e) {
    // Seen again tomorrow: each night looks back some days.
    console.error('voided', e instanceof Error ? e.message : 'error');
  }
  // Customers who deleted their data: the lengths are known now, or no log
  // will tell them any more.
  await env.DB.batch([
    env.DB
      .prepare(
        `DELETE FROM meetings WHERE EXISTS (SELECT 1 FROM listens l WHERE l.owner=meetings.owner
           AND l.meeting=meetings.meeting AND l.forget=1 AND (l.settled=1 OR l.opened_at<?1))
         AND NOT EXISTS (SELECT 1 FROM listens l WHERE l.owner=meetings.owner
           AND l.meeting=meetings.meeting AND (l.forget=0 OR (l.settled=0 AND l.opened_at>=?1)))`,
      )
      .bind(now - 2 * 86_400_000),
    env.DB.prepare('DELETE FROM listens WHERE forget=1 AND (settled=1 OR opened_at<?)').bind(now - 2 * 86_400_000),
    env.DB.prepare('DELETE FROM links WHERE at<?').bind(now - 30 * 86_400_000),
  ]);
  const ago = (days: number) => dayOf(now - days * 86_400_000);
  await env.DB.batch([
    env.DB.prepare('DELETE FROM rate WHERE day<?').bind(dayOf(now)),
    env.DB.prepare('DELETE FROM blocks WHERE until<?').bind(now),
    env.DB.prepare('DELETE FROM meetings WHERE day<?').bind(ago(90)),
    env.DB.prepare('DELETE FROM listens WHERE day<?').bind(ago(90)),
    env.DB.prepare('DELETE FROM reports WHERE day<?').bind(ago(REPORT_DAYS)),
    env.DB.prepare('DELETE FROM shared_words WHERE day<?').bind(ago(IMPROVE_DAYS)),
    env.DB.prepare('DELETE FROM ideas WHERE day<?').bind(ago(IMPROVE_DAYS)),
    env.DB.prepare('DELETE FROM spend WHERE day<?').bind(ago(400)),
    env.DB.prepare("DELETE FROM usage WHERE period<>'trial' AND period<?").bind(ago(400).slice(0, 7)),
    // An install not seen for 13 months.
    env.DB.prepare('DELETE FROM devices WHERE last_day<?').bind(ago(395)),
  ]);
  await consumeLate(env, http, now);
  const due = await env.DB
    .prepare("SELECT token FROM purchases WHERE state<>'expired' AND expires_at<? ORDER BY checked_at LIMIT 40")
    .bind(now)
    .all<{ token: string }>();
  for (const { token } of due.results) {
    try {
      await savePurchase(env, http, now, token);
    } catch (e) {
      if (!(e instanceof HttpError)) throw e;
      if (e.status === 402) {
        await expire(env.DB, token).run();
      }
    }
  }
}

export default {
  fetch: (req: Request, env: Env, ctx: ExecutionContext) =>
    handle(req, env, {
      http: (i, o) => fetch(i, o),
      now: Date.now,
      waitUntil: (p) => ctx.waitUntil(p),
    }),
  scheduled: (_: ScheduledController, env: Env, ctx: ExecutionContext) =>
    ctx.waitUntil(nightly(env, (i, o) => fetch(i, o), Date.now())),
};
