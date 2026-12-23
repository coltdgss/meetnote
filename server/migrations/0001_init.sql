-- No meeting content, name, email or IP address is stored in any table.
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
  checked_at INTEGER NOT NULL
);

-- owner = 'd:<device>' or 'p:<purchase>'; period = 'YYYY-MM' or 'once'.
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
