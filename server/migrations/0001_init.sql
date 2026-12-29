-- No meeting content, name, email or IP address is stored in any table,
-- except what a customer types or includes in a report (table reports).
CREATE TABLE devices (
  id TEXT PRIMARY KEY,
  secret_hash TEXT NOT NULL,
  created_day TEXT NOT NULL,
  last_day TEXT NOT NULL,
  purchase_id TEXT,
  linked_at INTEGER
);
CREATE INDEX devices_purchase ON devices(purchase_id);

-- One row per Play subscription. id = SHA-256 of the first token of the
-- chain, so an upgrade or a re-subscription keeps its usage.
CREATE TABLE purchases (
  id TEXT PRIMARY KEY,
  token TEXT NOT NULL UNIQUE,
  product TEXT NOT NULL,
  plan TEXT NOT NULL,
  state TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  auto_renew INTEGER NOT NULL,
  trial INTEGER NOT NULL,
  test INTEGER NOT NULL,
  currency TEXT,
  price_micros INTEGER,
  period TEXT,
  -- For statistics: when the trial and the first paid period began, when
  -- and why it was cancelled, and the billing country. Times in ms.
  trial_at INTEGER,
  paid_at INTEGER,
  cancel_at INTEGER,
  cancel_by TEXT,
  cancel_reason TEXT,
  country TEXT,
  checked_at INTEGER NOT NULL
);

-- Extra AI minutes bought once. id = SHA-256 of the token. Limits are those
-- of the day it was bought. Times in ms.
CREATE TABLE packs (
  id TEXT PRIMARY KEY,
  token TEXT NOT NULL UNIQUE,
  product TEXT NOT NULL,
  purchase_id TEXT NOT NULL,
  minutes INTEGER NOT NULL,
  cost_usd REAL NOT NULL,
  bought_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  consumed INTEGER NOT NULL,
  refunded INTEGER NOT NULL,
  test INTEGER NOT NULL,
  country TEXT
);
CREATE INDEX packs_purchase ON packs(purchase_id);

-- owner = 'p:<purchase>' with period 'YYYY-MM' or 'trial', or
-- 'k:<pack>' with period 'pack'.
CREATE TABLE usage (
  owner TEXT NOT NULL,
  period TEXT NOT NULL,
  minutes INTEGER NOT NULL DEFAULT 0,
  cost_micros INTEGER NOT NULL DEFAULT 0,
  requests INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (owner, period)
);

CREATE TABLE meetings (
  owner TEXT NOT NULL,
  meeting TEXT NOT NULL,
  minutes INTEGER NOT NULL,
  day TEXT NOT NULL,
  PRIMARY KEY (owner, meeting)
);

-- What all customers together spend on AI in a day; the hard stop.
CREATE TABLE spend (
  day TEXT NOT NULL,
  pool TEXT NOT NULL,
  cost_micros INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, pool)
);

-- Counters for T-HUB: totals per day, never per person.
CREATE TABLE daily (
  day TEXT NOT NULL,
  name TEXT NOT NULL,
  key TEXT NOT NULL DEFAULT '',
  n INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, name, key)
);

-- How many customers are in each habit group (src/habits.ts). Counts of
-- at least 10 people, one night per week; no install or purchase number.
CREATE TABLE habits (
  day TEXT NOT NULL,
  start_week TEXT NOT NULL,
  plan TEXT NOT NULL,
  country TEXT NOT NULL,
  habit TEXT NOT NULL,
  n INTEGER NOT NULL,
  PRIMARY KEY (day, start_week, plan, country, habit)
);

-- AI content that customers reported. Not linked to an install.
CREATE TABLE reports (
  id TEXT PRIMARY KEY,
  day TEXT NOT NULL,
  reason TEXT NOT NULL,
  place TEXT NOT NULL,
  note TEXT NOT NULL,
  text TEXT NOT NULL
);
CREATE INDEX reports_day ON reports(day);

-- Rate limits. key holds a hash salted per day, deleted the next day.
CREATE TABLE rate (
  day TEXT NOT NULL,
  key TEXT NOT NULL,
  n INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, key)
);

CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

CREATE TABLE audit (
  at INTEGER NOT NULL,
  actor TEXT NOT NULL,
  key TEXT NOT NULL,
  old TEXT,
  new TEXT NOT NULL
);

-- Accounts paused for a while: they asked faster than a person can, or the
-- Owner paused them. owner = 'p:<purchase>' or 'd:<install>'. until in ms.
CREATE TABLE blocks (
  owner TEXT PRIMARY KEY,
  until INTEGER NOT NULL
);
