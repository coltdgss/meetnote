-- Online minutes a meeting went past the allowance: taken off the next
-- period the customer has. due: that period, once it has begun.
CREATE TABLE overruns (
  owner TEXT NOT NULL,
  period TEXT NOT NULL,
  minutes INTEGER NOT NULL DEFAULT 0,
  due TEXT,
  PRIMARY KEY (owner, period)
);
