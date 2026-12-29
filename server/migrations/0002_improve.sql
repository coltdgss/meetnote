-- What customers share to improve the app (src/improve.ts), only after they
-- turned it on. sharer = SHA-256 of a random number the app makes for this
-- alone: it is not the install number, and lets the app take everything back.
-- agreed_on and terms: when they agreed, and to which wording.
CREATE TABLE shared_words (
  sharer TEXT NOT NULL,
  lang TEXT NOT NULL,
  wrong TEXT NOT NULL,
  correct TEXT NOT NULL,
  agreed_on TEXT NOT NULL,
  terms INTEGER NOT NULL,
  day TEXT NOT NULL,
  PRIMARY KEY (sharer, lang, wrong, correct)
);
CREATE INDEX shared_words_pair ON shared_words(lang, wrong, correct);
CREATE INDEX shared_words_day ON shared_words(day);

-- The Owner's decision on a pair; those with active=1 go to every app.
CREATE TABLE word_fixes (
  lang TEXT NOT NULL,
  wrong TEXT NOT NULL,
  correct TEXT NOT NULL,
  active INTEGER NOT NULL,
  day TEXT NOT NULL,
  PRIMARY KEY (lang, wrong)
);

-- Suggestions typed by customers. Not linked to an install.
CREATE TABLE ideas (
  id TEXT PRIMARY KEY,
  day TEXT NOT NULL,
  topic TEXT NOT NULL,
  text TEXT NOT NULL
);
CREATE INDEX ideas_day ON ideas(day);
