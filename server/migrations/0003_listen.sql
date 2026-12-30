-- One row per connection to the speech service (src/listen.ts). Holds times
-- and lengths, never sound or words. Times in ms, lengths in seconds.
CREATE TABLE listens (
  id TEXT PRIMARY KEY,
  owner TEXT NOT NULL,
  meeting TEXT NOT NULL,
  -- The plan the meeting began with stays with it to its end.
  plan TEXT NOT NULL,
  trial INTEGER NOT NULL,
  opened_at INTEGER NOT NULL,
  last_at INTEGER NOT NULL,
  day TEXT NOT NULL,
  granted INTEGER NOT NULL,
  translated INTEGER NOT NULL,
  heard INTEGER NOT NULL DEFAULT 0,
  closed INTEGER NOT NULL DEFAULT 0,
  -- 1 once the length comes from the service's own log.
  settled INTEGER NOT NULL DEFAULT 0,
  -- A part heard again after the meeting: which one, and whether it worked.
  again INTEGER NOT NULL DEFAULT 0,
  part_from REAL,
  part_to REAL,
  used INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX listens_meeting ON listens(owner, meeting);
CREATE INDEX listens_day ON listens(day);
