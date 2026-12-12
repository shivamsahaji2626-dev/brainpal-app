'use strict';

/**
 * Database access. Uses PostgreSQL through `pg`.
 * Tests pass their own pool (pg-mem) to createDb().
 */

const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id               TEXT PRIMARY KEY,
  android_device_id TEXT,
  display_name     TEXT NOT NULL DEFAULT '',
  display_photo_url TEXT NOT NULL DEFAULT '',
  daily_limit      INTEGER NOT NULL DEFAULT 50,
  created_ms       BIGINT NOT NULL,
  last_seen_ms     BIGINT NOT NULL,
  last_sync_ms     BIGINT NOT NULL DEFAULT 0,
  google_sub       TEXT UNIQUE,
  email            TEXT NOT NULL DEFAULT '',
  pro_until        BIGINT NOT NULL DEFAULT 0,
  invited_by       TEXT,
  give_get_granted BOOLEAN NOT NULL DEFAULT FALSE,
  found_via        TEXT NOT NULL DEFAULT '',
  creator_code     TEXT NOT NULL DEFAULT '',
  backup_json      TEXT,
  backup_ms        BIGINT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS auth_tokens (
  token_hash  TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL,
  created_ms  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS feedback (
  id          SERIAL PRIMARY KEY,
  user_id     TEXT,
  kind        TEXT NOT NULL,
  category    TEXT NOT NULL DEFAULT '',
  message     TEXT NOT NULL,
  app_version TEXT NOT NULL DEFAULT '',
  created_ms  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS votes (
  voter_id    TEXT NOT NULL,
  target_id   TEXT NOT NULL,
  app_key     TEXT NOT NULL,
  created_ms  BIGINT NOT NULL,
  PRIMARY KEY (voter_id, target_id)
);

CREATE TABLE IF NOT EXISTS friendships (
  user_id    TEXT NOT NULL,
  friend_id  TEXT NOT NULL,
  since_ms   BIGINT NOT NULL,
  PRIMARY KEY (user_id, friend_id)
);

CREATE TABLE IF NOT EXISTS daily_splits (
  user_id           TEXT NOT NULL,
  stats_date        TEXT NOT NULL,
  android_device_id TEXT NOT NULL,
  app_package       TEXT NOT NULL,
  display_name      TEXT NOT NULL DEFAULT '',
  reel_count        INTEGER NOT NULL DEFAULT 0,
  view_duration_ms  BIGINT NOT NULL DEFAULT 0,
  updated_ms        BIGINT NOT NULL,
  PRIMARY KEY (user_id, stats_date, android_device_id, app_package)
);

CREATE TABLE IF NOT EXISTS reactions (
  id           SERIAL PRIMARY KEY,
  from_user    TEXT NOT NULL,
  to_user      TEXT NOT NULL,
  kind         TEXT NOT NULL,
  stats_date   TEXT NOT NULL,
  friend_reels INTEGER,
  created_ms   BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS purchases (
  token_hash   TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL,
  product_id   TEXT NOT NULL,
  expiry_ms    BIGINT NOT NULL DEFAULT 0,
  offer        TEXT NOT NULL DEFAULT '',
  created_ms   BIGINT NOT NULL DEFAULT 0,
  updated_ms   BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS integrity_checks (
  user_id      TEXT PRIMARY KEY,
  app_verdict  TEXT NOT NULL DEFAULT '',
  licensed     TEXT NOT NULL DEFAULT '',
  device_ok    BOOLEAN NOT NULL DEFAULT FALSE,
  checked_ms   BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS rzp_payments (
  id            TEXT PRIMARY KEY,
  user_id       TEXT NOT NULL,
  plan          TEXT NOT NULL,
  kind          TEXT NOT NULL,
  amount_paise  INTEGER NOT NULL,
  days          INTEGER NOT NULL,
  ext_token     TEXT NOT NULL DEFAULT '',
  url           TEXT NOT NULL DEFAULT '',
  status        TEXT NOT NULL DEFAULT 'created',
  reported      BOOLEAN NOT NULL DEFAULT FALSE,
  created_ms    BIGINT NOT NULL,
  paid_ms       BIGINT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS app_settings (
  key          TEXT PRIMARY KEY,
  value        TEXT NOT NULL,
  updated_ms   BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS push_tokens (
  token        TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL,
  updated_ms   BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_friendships_friend ON friendships (friend_id);
CREATE INDEX IF NOT EXISTS idx_push_user ON push_tokens (user_id);
CREATE INDEX IF NOT EXISTS idx_splits_date ON daily_splits (stats_date, user_id);
CREATE INDEX IF NOT EXISTS idx_reactions_to ON reactions (to_user, created_ms);
CREATE INDEX IF NOT EXISTS idx_tokens_user ON auth_tokens (user_id);
`;

function createDb(pool) {
  return {
    pool,
    query: (text, params) => pool.query(text, params),
    async migrate() {
      for (const stmt of SCHEMA.split(';').map((s) => s.trim()).filter(Boolean)) {
        await pool.query(stmt);
      }
    },
  };
}

function createPgPool(connectionString) {
  const { Pool } = require('pg');
  const needsSsl = !/sslmode=disable/.test(connectionString) && !/localhost|127\.0\.0\.1/.test(connectionString);
  return new Pool({
    connectionString,
    ssl: needsSsl ? { rejectUnauthorized: false } : false,
    max: 5,
  });
}

module.exports = { createDb, createPgPool, SCHEMA };
