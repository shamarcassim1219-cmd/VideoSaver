CREATE TABLE IF NOT EXISTS licenses (
  license_key  TEXT PRIMARY KEY,
  note         TEXT NOT NULL DEFAULT '',
  days         INTEGER NOT NULL DEFAULT 30,   -- 0 = lifetime
  max_devices  INTEGER NOT NULL DEFAULT 1,
  created_at   INTEGER NOT NULL,
  activated_at INTEGER,
  expires_at   INTEGER,                        -- set on first activation
  revoked      INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS devices (
  license_key TEXT NOT NULL,
  device      TEXT NOT NULL,
  first_seen  INTEGER NOT NULL,
  last_seen   INTEGER NOT NULL,
  PRIMARY KEY (license_key, device)
);
