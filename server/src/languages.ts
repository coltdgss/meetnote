import type { Env } from './config';
import { allow, count, dayOf, HttpError, sha256 } from './util';

/// Display languages customers ask for. Only a daily total per language is
/// kept, never who asked.

/** Same codes as lib/services/ui_languages.dart; a test compares them. */
export const REQUESTABLE = [
  'af', 'sq', 'am', 'ar', 'hy', 'az', 'eu', 'be', 'bn', 'bs', 'bg', 'my', 'ca', 'zh-Hans', 'hr', 'cs', 'da', 'et',
  'fil', 'fi', 'gl', 'ka', 'el', 'gu', 'he', 'hi', 'hu', 'is', 'kn', 'kk', 'km', 'ky', 'lo', 'lv', 'lt', 'mk', 'ms',
  'ml', 'mr', 'mn', 'ne', 'no', 'fa', 'pa', 'ro', 'ru', 'sr', 'si', 'sk', 'sl', 'sw', 'ta', 'te', 'th', 'uk', 'ur',
  'uz', 'zu',
];

/** The languages the app is shown in, which a translation report names. */
export const UI_LANGUAGES = [
  'vi', 'ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', 'fr', 'it', 'id', 'nl', 'pl', 'tr', 'sv',
];

/** Counts a language once per install and day: asking twice is no second wish. */
export async function requestLanguage(env: Env, now: number, device: string, body: Record<string, unknown>) {
  const { lang } = body;
  if (!REQUESTABLE.includes(lang as string)) throw new HttpError(400, 'bad_request');
  // Scrambled, so the rate table does not say which install wants what.
  const who = await sha256(`${dayOf(now)}|${device}|${lang}|${env.HUB_OWNER_TOKEN ?? ''}`);
  if (await allow(env.DB, now, `lang:${who}`, 1)) {
    await count(env.DB, now, 'language_request', lang as string).run();
  }
  return { ok: true };
}
