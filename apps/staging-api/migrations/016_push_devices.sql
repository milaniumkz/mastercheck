CREATE TABLE push_devices (
  token text PRIMARY KEY,
  session_hash text NOT NULL REFERENCES sessions(token_hash) ON DELETE CASCADE,
  platform text NOT NULL CHECK (platform IN ('web', 'android', 'ios')),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (session_hash, platform)
);
