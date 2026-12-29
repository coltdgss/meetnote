import type { Env } from './config';
import { count, dayOf, HttpError, randomHex, sha256 } from './util';

/// How the app gets better from use. Customers who agreed share the words
/// they corrected in transcripts made on their device; once several people
/// made the same correction the Owner sees it, and one that the Owner accepts
/// goes to every app. No audio, no sentence, nothing an AI provider wrote:
/// their terms forbid learning from it.

/** A pair is shown to the Owner only when this many people sent it, so a
 *  name or secret from one meeting stays unseen. A proposal. */
export const MIN_SHARERS = 3;

/** Shared words and suggestions are deleted after this many days; the
 *  privacy policy says so. */
export const IMPROVE_DAYS = 365;

const MAX_WORDS = 50;
const RESULTS = ['good', 'bad', 'invented', 'missed', 'words', 'speaker', 'other'];
const TOPICS = ['transcript', 'translation', 'report', 'other'];
const MAX_IDEA = 2000;

const isLang = (v: unknown): v is string => typeof v === 'string' && /^[a-z]{2,3}$/.test(v);

/** A word or short phrase without digits or addresses; null otherwise. The
 *  app checks the same and more before sending. */
function phrase(v: unknown): string | null {
  if (typeof v !== 'string') return null;
  const s = v.trim().normalize('NFC');
  if (s.length < 2 || s.length > 50 || /[\p{N}@/\\\n]/u.test(s)) return null;
  return s.split(/\s+/).length <= 6 ? s : null;
}

function pair(v: unknown): { lang: string; wrong: string; correct: string } | null {
  const w = v as Record<string, unknown> | null;
  const wrong = phrase(w?.wrong);
  const correct = phrase(w?.right);
  return w && isLang(w.lang) && wrong && correct && wrong !== correct ? { lang: w.lang, wrong, correct } : null;
}

function sharerOf(v: unknown): Promise<string> {
  if (typeof v !== 'string' || !/^[0-9a-f]{32}$/.test(v)) throw new HttpError(400, 'bad_request');
  return sha256(v);
}

export async function saveShared(env: Env, now: number, body: Record<string, unknown>) {
  const { words, ratings, agreed_on, terms } = body;
  const sharer = await sharerOf(body.sharer);
  const lists = [words, ratings];
  if (
    typeof agreed_on !== 'string' ||
    !/^\d{4}-\d{2}-\d{2}$/.test(agreed_on) ||
    !Number.isInteger(terms) ||
    lists.some((l) => !Array.isArray(l) || l.length > MAX_WORDS)
  ) {
    throw new HttpError(400, 'bad_request');
  }
  const pairs = (words as unknown[]).map(pair).filter((p) => p !== null);
  // Ratings only add to the totals of the day: nobody's own is kept.
  const rated = (ratings as Record<string, unknown>[]).filter(
    (r) => isLang(r?.lang) && RESULTS.includes(r.result as string),
  );
  const todo = [
    ...pairs.map((p) =>
      env.DB
        .prepare(
          'INSERT OR IGNORE INTO shared_words(sharer,lang,wrong,correct,agreed_on,terms,day) VALUES(?,?,?,?,?,?,?)',
        )
        .bind(sharer, p.lang, p.wrong, p.correct, agreed_on, terms, dayOf(now)),
    ),
    ...rated.map((r) => count(env.DB, now, 'transcript_rating', `${r.lang}.${r.result}`)),
  ];
  if (todo.length) await env.DB.batch(todo);
  return { words: pairs.length, ratings: rated.length };
}

/** Consent taken back: everything this sharer sent goes. */
export async function forgetShared(env: Env, body: Record<string, unknown>) {
  await env.DB.prepare('DELETE FROM shared_words WHERE sharer=?').bind(await sharerOf(body.sharer)).run();
  return { ok: true };
}

export async function saveIdea(env: Env, now: number, body: Record<string, unknown>) {
  const { topic, text } = body;
  if (!TOPICS.includes(topic as string) || typeof text !== 'string' || !text.trim()) {
    throw new HttpError(400, 'bad_request');
  }
  // The customer sees this id, to quote when asking us to delete it.
  const id = randomHex(5);
  await env.DB.batch([
    env.DB
      .prepare('INSERT INTO ideas(id,day,topic,text) VALUES(?,?,?,?)')
      .bind(id, dayOf(now), topic, [...text.trim()].slice(0, MAX_IDEA).join('')),
    count(env.DB, now, 'ideas', topic as string),
  ]);
  return { id };
}

/** The corrections every app applies, by language. */
export async function wordFixes(env: Env) {
  const r = await env.DB
    .prepare('SELECT lang, wrong, correct FROM word_fixes WHERE active=1 ORDER BY lang, wrong')
    .all<{ lang: string; wrong: string; correct: string }>();
  const fixes: Record<string, Record<string, string>> = {};
  for (const f of r.results) (fixes[f.lang] ??= {})[f.wrong] = f.correct;
  return { fixes };
}

/** For the Owner: what several people corrected and is not decided yet, what
 *  was decided, and the latest suggestions. */
export async function improvements(env: Env) {
  const [proposed, decided, ideas] = await Promise.all([
    env.DB
      .prepare(
        `SELECT lang, wrong, correct AS "right", COUNT(*) AS people FROM shared_words s
         WHERE NOT EXISTS (SELECT 1 FROM word_fixes f
           WHERE f.lang=s.lang AND f.wrong=s.wrong AND f.correct=s.correct)
         GROUP BY lang, wrong, correct HAVING COUNT(*)>=?
         ORDER BY people DESC, lang, wrong LIMIT 200`,
      )
      .bind(MIN_SHARERS)
      .all(),
    env.DB
      .prepare('SELECT lang, wrong, correct AS "right", active, day FROM word_fixes ORDER BY day DESC, lang, wrong')
      .all(),
    env.DB.prepare('SELECT * FROM ideas ORDER BY day DESC, id LIMIT 200').all(),
  ]);
  return { proposed: proposed.results, decided: decided.results, ideas: ideas.results };
}

/** Accepts a correction for every app ({active: true}), or turns it down. */
export async function decideWord(env: Env, now: number, body: Record<string, unknown>) {
  const p = pair(body);
  if (!p || typeof body.active !== 'boolean') throw new HttpError(400, 'bad_request');
  const old = await env.DB
    .prepare('SELECT correct, active FROM word_fixes WHERE lang=? AND wrong=?')
    .bind(p.lang, p.wrong)
    .first();
  await env.DB.batch([
    env.DB
      .prepare(
        `INSERT INTO word_fixes(lang,wrong,correct,active,day) VALUES(?,?,?,?,?)
         ON CONFLICT(lang,wrong) DO UPDATE SET correct=excluded.correct, active=excluded.active, day=excluded.day`,
      )
      .bind(p.lang, p.wrong, p.correct, body.active ? 1 : 0, dayOf(now)),
    env.DB
      .prepare('INSERT INTO audit(at,actor,key,old,new) VALUES(?,?,?,?,?)')
      .bind(now, 'owner', `word.${p.lang}.${p.wrong}`, old ? JSON.stringify(old) : null, JSON.stringify({ correct: p.correct, active: body.active })),
  ]);
  return wordFixes(env);
}
