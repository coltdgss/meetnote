/// Everything that can be changed without a new app version. T-HUB edits
/// these through /v1/hub/settings; the values here are the starting point.

export interface Env {
  DB: D1Database;
  ASSETS?: Fetcher;
  PLAY_PACKAGE: string;
  ANTHROPIC_API_KEY?: string;
  /** Soniox project key for transcription; never leaves the server. */
  SONIOX_API_KEY?: string;
  /** Where that project keeps its data: '' (US), 'eu', 'jp' or 'in'. */
  SONIOX_REGION?: string;
  /** Google service account JSON with access to the Play app. */
  GOOGLE_SERVICE_ACCOUNT?: string;
  /** Shared secret in the Pub/Sub push address. */
  RTDN_SECRET?: string;
  /** Whether new installs must be the real app (appcheck.ts). */
  APP_CHECK?: string;
  /** The Owner's own limits against machines (guard.ts), as JSON. */
  GUARD_LIMITS?: string;
  /** Owner's key: may change every setting. */
  HUB_OWNER_TOKEN?: string;
  /** Key for automation: may only read, lower limits and switch off. */
  HUB_AUTO_TOKEN?: string;
}

export const APP_CODE = 'A001';

/** 'plus' has the short report, 'pro' (sold as Premium) the whole one. */
export type Plan = 'free' | 'plus' | 'pro';

/** Play product id -> plan. */
export const PRODUCTS: Record<string, Plan> = { meetnote_plus: 'plus', meetnote_pro: 'pro' };

/** One-time products in Play: extra AI minutes for subscribers, by product
 *  id. A size stays as it is while its product is on sale, because the name
 *  in Play says it. Owner 2026-12-24: USD 1.49, 2.79 and 5.99. */
export const PACKS: Record<string, number> = {
  meetnote_minutes_60: 60,
  meetnote_minutes_120: 120,
  meetnote_minutes_300: 300,
};

/** Always less than six months: Japan's rules for prepaid credit start
 *  there (a lawyer still has to confirm). */
export const PACK_DAYS = 180;

/** One-time products in Play that open a plan for some years: one payment,
 *  nothing renews. Play has no subscription longer than a year. */
export const TERMS: Record<string, { plan: Plan; years: number }> = {
  meetnote_plus_3y: { plan: 'plus', years: 3 },
};

export const MAX_DEVICES = 5;

/** USD per million tokens: input, cache write, cache read, output. */
export const PRICES: Record<string, [number, number, number, number]> = {
  'claude-opus-5-6': [4, 5, 0.2, 20],
  'claude-sonnet-5-6': [2, 2.5, 0.1, 10],
  'claude-haiku-5-5': [0.1, 0.125, 0.01, 0.5],
};

/** Models that cost more once the prompt passes [over] tokens. */
export const LONG_PRICES: Record<string, { over: number; price: [number, number, number, number] }> = {
  'claude-haiku-5-5': { over: 100_000, price: [0.5, 0.625, 0.05, 2.5] },
};

/** List price of the speech service, USD per hour. */
export const LISTEN_PRICES = { plain: 0.12, translated: 0.18 };

/** Models that take the server-side fallback after a refusal. Haiku has
 *  none and refuses the whole request when it is asked for. */
export const FALLBACK_MODELS = new Set(['claude-opus-5-6', 'claude-sonnet-5-6']);

/** What a request writes, as the app names it: for cost per part. */
export const PARTS = new Set([
  'exec',
  'overview',
  'summary',
  'details',
  'logic',
  'timeline',
  'synthesis',
  'follow_up',
  'second_language',
  'terms',
  'notes',
]);

/** Parts of a report only 'pro' includes. */
export const PRO_PARTS = new Set(['exec', 'logic', 'timeline', 'synthesis']);

/** Whether the speech service also translates in [plan]. The others
 *  translate on the device. */
export const translatesOnline = (plan: Plan): boolean => plan === 'pro';

export interface Settings {
  /** AI for every subscriber, or only for those still in the free trial. */
  ai_enabled: boolean;
  ai_trial_enabled: boolean;
  /** Whether the app offers the subscription. */
  sales_enabled: boolean;
  /** Whether a plan can be bought for some years at once (TERMS). */
  term_sales_enabled: boolean;
  /** Whether subscribers can buy extra minutes. */
  pack_sales_enabled: boolean;
  /** Draft notes while recording; costs extra AI per hour. */
  live_notes: boolean;
  /** Free trial of a subscription: minutes of meetings with AI, in all.
   *  Without a subscription there is no AI. */
  trial_minutes: number;
  /** Pro: minutes of meetings with AI, each calendar month (UTC). */
  pro_minutes: number;
  /** The same for plus, whose reports the light model writes. */
  plus_minutes: number;
  /** The app offers the launch price until this moment (ms) and to this
   *  many subscriptions, whichever comes first; 0 = no launch price. The
   *  price itself is an introductory offer in Play Console. */
  launch_until: number;
  launch_customers: number;
  /** AI cost allowed per hour of extra minutes, in USD, for packs bought
   *  from now on: 0.6 gives the packs $0.60, $1.20 and $3. */
  pack_cost_per_hour_usd: number;
  /** Online transcription and translation for subscribers; off: every
   *  meeting is transcribed on the device. */
  listen_enabled: boolean;
  /** Minutes a meeting that began within the allowance may go past it. */
  listen_over_minutes: number;
  /** How often one part may be transcribed again. */
  listen_again_times: number;
  /** Longest single connection to the speech service, in minutes. */
  listen_session_minutes: number;
  /** Minutes of connections one subscription may have open or closed without
   *  the speech service's own log confirming their length. */
  listen_unproven_minutes: number;
  /** Speech cost per day for everyone together, in USD. */
  daily_listen_cost_usd: number;
  /** The same for everyone in the free trial together. */
  daily_trial_listen_cost_usd: number;
  /** How often a subscription may be put on one more install in 30 days,
   *  the first ones included. */
  device_links: number;
  /** AI cost allowed per customer in the same span, in USD. */
  trial_cost_usd: number;
  pro_cost_usd: number;
  plus_cost_usd: number;
  /** AI cost allowed per day for everyone together, in USD. */
  daily_cost_usd: number;
  daily_trial_cost_usd: number;
  /** New installs one address may register in a day. */
  register_per_ip: number;
  model_report: string;
  model_fast: string;
  /** Two models share a report: model_report writes the director's report
   *  and the summary, model_mix everything lighter, at the same time. Off
   *  until the Owner has compared both ways without knowing which is which. */
  report_mix: boolean;
  /** model_mix translates a bilingual report into its second language
   *  instead of model_report writing both. Off until compared, as above. */
  report_translate: boolean;
  /** Takes the place of model_fast while report_mix is on, and translates
   *  while report_translate is. */
  model_mix: string;
}

export const DEFAULTS: Settings = {
  ai_enabled: true,
  ai_trial_enabled: true,
  sales_enabled: true,
  term_sales_enabled: true,
  // Off until a real meeting hour is measured to cost no more than
  // pack_cost_per_hour_usd: above it, bought minutes would stop early.
  pack_sales_enabled: false,
  live_notes: true,
  trial_minutes: 120,
  pro_minutes: 600,
  plus_minutes: 600,
  launch_until: 0,
  launch_customers: 0,
  pack_cost_per_hour_usd: 0.6,
  listen_enabled: true,
  listen_over_minutes: 60,
  listen_again_times: 1,
  listen_session_minutes: 30,
  listen_unproven_minutes: 240,
  daily_listen_cost_usd: 20,
  daily_trial_listen_cost_usd: 5,
  device_links: 10,
  trial_cost_usd: 2,
  pro_cost_usd: 3,
  plus_cost_usd: 1,
  daily_cost_usd: 20,
  daily_trial_cost_usd: 5,
  register_per_ip: 10,
  // Sonnet keeps the yearly plan above cost; T-HUB can switch to Opus.
  model_report: 'claude-sonnet-5-6',
  model_fast: 'claude-sonnet-5-6',
  report_mix: false,
  report_translate: false,
  model_mix: 'claude-haiku-5-5',
};

export async function loadSettings(db: D1Database): Promise<Settings> {
  const rows = await db
    .prepare('SELECT key, value FROM settings')
    .all<{ key: string; value: string }>();
  const out: Record<string, unknown> = { ...DEFAULTS };
  for (const r of rows.results) {
    if (r.key in DEFAULTS) out[r.key] = JSON.parse(r.value);
  }
  return out as unknown as Settings;
}
