import { type Env, type Plan, PRODUCTS, TERMS } from './config';
import { HttpError } from './util';

/// Google Play Developer API: the only source that says whether somebody
/// has paid. Nothing the app claims about a purchase is trusted.

export type Fetch = typeof fetch;

export interface PlaySub {
  product: string;
  plan: Plan;
  state: string;
  expiresAt: number;
  autoRenew: boolean;
  trial: boolean;
  test: boolean;
  acknowledged: boolean;
  linkedToken?: string;
  currency?: string;
  priceMicros?: number;
  period?: string;
  startedAt?: number;
  /** Billing country when the subscription was granted. */
  country?: string;
  cancel?: Cancel;
}

export interface Cancel {
  by: 'user' | 'system' | 'developer' | 'replaced' | null;
  /** Only known when the customer cancelled. */
  at?: number;
  /** The choice in Play's survey; what they typed is not read. */
  reason?: string;
}

const b64url = (data: Uint8Array | string): string => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};

const cached: Record<string, { key: string; token: string; until: number }> = {};

export async function accessToken(
  env: Env,
  http: Fetch,
  now: number,
  scope: 'androidpublisher' | 'playintegrity' = 'androidpublisher',
): Promise<string> {
  if (!env.GOOGLE_SERVICE_ACCOUNT) throw new HttpError(503, 'purchases_not_configured');
  const sa = JSON.parse(env.GOOGLE_SERVICE_ACCOUNT) as {
    client_email: string;
    private_key: string;
  };
  const kept = cached[scope];
  if (kept && kept.key === sa.client_email && kept.until > now) return kept.token;
  const iat = Math.floor(now / 1000);
  const body = `${b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: `https://www.googleapis.com/auth/${scope}`,
      aud: 'https://oauth2.googleapis.com/token',
      iat,
      exp: iat + 3600,
    }),
  )}`;
  const der = Uint8Array.from(
    atob(sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s/g, '')),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(body));
  const res = await http('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${body}.${b64url(new Uint8Array(sig))}`,
    }).toString(),
  });
  if (!res.ok) throw new HttpError(502, 'google_auth_failed');
  const t = (await res.json()) as { access_token: string; expires_in: number };
  cached[scope] = { key: sa.client_email, token: t.access_token, until: now + (t.expires_in - 120) * 1000 };
  return t.access_token;
}

const base = (env: Env) =>
  `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${env.PLAY_PACKAGE}`;

export async function fetchSubscription(
  env: Env,
  http: Fetch,
  now: number,
  token: string,
): Promise<PlaySub> {
  const auth = await accessToken(env, http, now);
  const res = await http(
    `${base(env)}/purchases/subscriptionsv2/tokens/${encodeURIComponent(token)}`,
    { headers: { authorization: `Bearer ${auth}` } },
  );
  if (res.status === 400 || res.status === 404 || res.status === 410) {
    throw new HttpError(402, 'purchase_not_found');
  }
  if (!res.ok) throw new HttpError(502, 'google_unavailable');
  const p = (await res.json()) as {
    subscriptionState?: string;
    acknowledgementState?: string;
    linkedPurchaseToken?: string;
    testPurchase?: object;
    startTime?: string;
    regionCode?: string;
    canceledStateContext?: {
      userInitiatedCancellation?: { cancelTime?: string; cancelSurveyResult?: { reason?: string } };
      systemInitiatedCancellation?: object;
      developerInitiatedCancellation?: object;
      replacementCancellation?: object;
    };
    lineItems?: {
      productId: string;
      expiryTime?: string;
      autoRenewingPlan?: {
        autoRenewEnabled?: boolean;
        recurringPrice?: { currencyCode?: string; units?: string; nanos?: number };
      };
      offerDetails?: { basePlanId?: string; offerId?: string };
      offerPhase?: { freeTrial?: object };
    }[];
  };
  const item = p.lineItems?.find((i) => PRODUCTS[i.productId]);
  const plan = item && PRODUCTS[item.productId];
  if (!item || !plan) throw new HttpError(402, 'unknown_product');
  const state = (p.subscriptionState ?? '').replace('SUBSCRIPTION_STATE_', '').toLowerCase();
  const c = p.canceledStateContext;
  const user = c?.userInitiatedCancellation;
  const survey = user?.cancelSurveyResult?.reason?.replace('CANCEL_SURVEY_REASON_', '').toLowerCase();
  const price = item.autoRenewingPlan?.recurringPrice;
  return {
    product: item.productId,
    plan,
    state,
    expiresAt: item.expiryTime ? Date.parse(item.expiryTime) : 0,
    autoRenew: item.autoRenewingPlan?.autoRenewEnabled === true,
    trial: item.offerPhase?.freeTrial !== undefined,
    test: p.testPurchase !== undefined,
    acknowledged: p.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED',
    linkedToken: p.linkedPurchaseToken,
    currency: price?.currencyCode,
    priceMicros: price ? Number(price.units ?? 0) * 1e6 + Math.round((price.nanos ?? 0) / 1000) : undefined,
    period: item.offerDetails?.basePlanId,
    startedAt: p.startTime ? Date.parse(p.startTime) : undefined,
    country: p.regionCode,
    cancel:
      state === 'canceled' || state === 'expired'
        ? {
            by: user
              ? 'user'
              : c?.systemInitiatedCancellation
                ? 'system'
                : c?.developerInitiatedCancellation
                  ? 'developer'
                  : c?.replacementCancellation
                    ? 'replaced'
                    : null,
            at: user?.cancelTime ? Date.parse(user.cancelTime) : undefined,
            reason: survey === 'unspecified' ? undefined : survey,
          }
        : undefined,
  };
}

/** Play refunds a purchase that is not acknowledged within three days. */
export async function acknowledge(
  env: Env,
  http: Fetch,
  now: number,
  product: string,
  token: string,
): Promise<void> {
  const auth = await accessToken(env, http, now);
  const kind = TERMS[product] ? 'products' : 'subscriptions';
  const res = await http(
    `${base(env)}/purchases/${kind}/${product}/tokens/${encodeURIComponent(token)}:acknowledge`,
    {
      method: 'POST',
      headers: { authorization: `Bearer ${auth}`, 'content-type': 'application/json' },
      body: '{}',
    },
  );
  if (!res.ok) throw new HttpError(502, 'acknowledge_failed');
}

/** Tokens of purchases and subscriptions whose money went back since [from]
 *  (at most 30 days): refunded, revoked or charged back. */
export async function fetchVoided(env: Env, http: Fetch, now: number, from: number): Promise<string[]> {
  const auth = await accessToken(env, http, now);
  const tokens: string[] = [];
  let page = '';
  for (let i = 0; i < 10; i++) {
    // type 1: subscriptions as well.
    const q = new URLSearchParams({ startTime: String(from), type: '1', maxResults: '1000' });
    if (page) q.set('token', page);
    const res = await http(`${base(env)}/purchases/voidedpurchases?${q}`, {
      headers: { authorization: `Bearer ${auth}` },
    });
    if (!res.ok) throw new HttpError(502, 'google_unavailable');
    const j = (await res.json()) as {
      voidedPurchases?: { purchaseToken?: string }[];
      tokenPagination?: { nextPageToken?: string };
    };
    for (const v of j.voidedPurchases ?? []) if (v.purchaseToken) tokens.push(v.purchaseToken);
    page = j.tokenPagination?.nextPageToken ?? '';
    if (!page) break;
  }
  return tokens;
}

export interface PlayPack {
  /** What was bought, in Play's words and not the app's. */
  product?: string;
  state: 'purchased' | 'canceled' | 'pending';
  consumed: boolean;
  acknowledged: boolean;
  boughtAt: number;
  test: boolean;
  country?: string;
}

/** A one-time product: a pack of extra minutes, or a plan for some years. */
export async function fetchPack(env: Env, http: Fetch, now: number, token: string): Promise<PlayPack> {
  const auth = await accessToken(env, http, now);
  const res = await http(
    `${base(env)}/purchases/productsv2/tokens/${encodeURIComponent(token)}`,
    { headers: { authorization: `Bearer ${auth}` } },
  );
  if (res.status === 400 || res.status === 404 || res.status === 410) {
    throw new HttpError(402, 'purchase_not_found');
  }
  if (!res.ok) throw new HttpError(502, 'google_unavailable');
  const p = (await res.json()) as {
    productLineItem?: { productId?: string; productOfferDetails?: { consumptionState?: string } }[];
    purchaseStateContext?: { purchaseState?: string };
    testPurchaseContext?: object;
    purchaseCompletionTime?: string;
    acknowledgementState?: string;
    regionCode?: string;
  };
  const item = p.productLineItem?.[0];
  const state = p.purchaseStateContext?.purchaseState;
  return {
    product: item?.productId,
    state: state === 'PURCHASED' ? 'purchased' : state === 'PENDING' ? 'pending' : 'canceled',
    consumed: item?.productOfferDetails?.consumptionState === 'CONSUMPTION_STATE_CONSUMED',
    acknowledged: p.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED',
    boughtAt: p.purchaseCompletionTime ? Date.parse(p.purchaseCompletionTime) : now,
    test: p.testPurchaseContext !== undefined,
    country: p.regionCode,
  };
}

/** A plan bought once for some years, told like a subscription that does not
 *  renew. Play keeps such a purchase for good: once its time is over it is
 *  consumed, so that the customer can buy again. */
export async function fetchTerm(env: Env, http: Fetch, now: number, token: string): Promise<PlaySub> {
  const p = await fetchPack(env, http, now, token);
  const term = TERMS[p.product ?? ''];
  if (!term) throw new HttpError(402, 'unknown_product');
  if (p.state === 'pending') throw new HttpError(402, 'purchase_not_active', { state: p.state });
  const end = new Date(p.boughtAt);
  end.setUTCFullYear(end.getUTCFullYear() + term.years);
  const over = end.getTime() <= now;
  if (over && p.state === 'purchased' && !p.consumed) await consumePack(env, http, now, p.product!, token);
  const paid = p.state === 'purchased' && !over;
  return {
    product: p.product!,
    plan: term.plan,
    state: paid ? 'active' : 'expired',
    expiresAt: end.getTime(),
    autoRenew: false,
    trial: false,
    test: p.test,
    acknowledged: p.acknowledged || p.consumed,
    period: `${term.years}_years`,
    startedAt: p.boughtAt,
    country: p.country,
    cancel: paid ? undefined : { by: null, at: over ? end.getTime() : undefined },
  };
}

/** Also acknowledges the purchase, and lets the customer buy another one. */
export async function consumePack(
  env: Env,
  http: Fetch,
  now: number,
  product: string,
  token: string,
): Promise<void> {
  const auth = await accessToken(env, http, now);
  const res = await http(
    `${base(env)}/purchases/products/${product}/tokens/${encodeURIComponent(token)}:consume`,
    { method: 'POST', headers: { authorization: `Bearer ${auth}` } },
  );
  if (!res.ok) throw new HttpError(502, 'consume_failed');
}
