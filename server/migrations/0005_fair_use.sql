-- Which install a connection belongs to: one at a time per subscription.
ALTER TABLE listens ADD COLUMN device TEXT NOT NULL DEFAULT '';
-- 1: its customer deleted their data. Kept without the install until its
-- length is known, then deleted with the meeting's count.
ALTER TABLE listens ADD COLUMN forget INTEGER NOT NULL DEFAULT 0;
CREATE INDEX listens_open ON listens(owner, settled, opened_at);

-- When Google Play last confirmed the app of this install, in ms.
ALTER TABLE devices ADD COLUMN app_ok_at INTEGER;

-- Each time a subscription was put on one more install, for the limit per
-- 30 days. Does not say which install.
CREATE TABLE links (
  purchase_id TEXT NOT NULL,
  at INTEGER NOT NULL
);
CREATE INDEX links_purchase ON links(purchase_id, at);
