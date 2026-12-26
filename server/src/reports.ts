import type { Env } from './config';
import { count, dayOf, HttpError, randomHex } from './util';

/// Customers report offensive or wrong AI content from inside the app
/// (Google Play's AI-generated content policy). A report holds only what
/// the customer chose to send, and never which install it came from.

const REASONS = ['offensive', 'wrong', 'privacy', 'other'];
const PLACES = ['report', 'answer'];
const MAX_NOTE = 1000;
const MAX_TEXT = 4000;

/** Reports are deleted after this many days; the privacy policy says so. */
export const REPORT_DAYS = 180;

const cut = (v: unknown, max: number): string =>
  typeof v === 'string' ? [...v.trim()].slice(0, max).join('') : '';

export async function saveReport(env: Env, now: number, body: Record<string, unknown>) {
  const { reason, place, note, text } = body;
  if (!REASONS.includes(reason as string) || !PLACES.includes(place as string)) {
    throw new HttpError(400, 'bad_request');
  }
  // The customer sees this id, to quote when asking us to delete the report.
  const id = randomHex(5);
  await env.DB.batch([
    env.DB
      .prepare('INSERT INTO reports(id,day,reason,place,note,text) VALUES(?,?,?,?,?,?)')
      .bind(id, dayOf(now), reason, place, cut(note, MAX_NOTE), cut(text, MAX_TEXT)),
    count(env.DB, now, 'ai_reports', reason as string),
  ]);
  return { id };
}

export async function listReports(env: Env) {
  const r = await env.DB.prepare('SELECT * FROM reports ORDER BY day DESC, id LIMIT 200').all();
  return { reports: r.results };
}
