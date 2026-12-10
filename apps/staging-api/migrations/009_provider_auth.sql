CREATE TABLE mastercheck_auth_profile (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  name text NOT NULL CHECK (name IN ('synthetic', 'provider-auth'))
);

CREATE TABLE provider_otp_challenges (
  id uuid PRIMARY KEY,
  phone text NOT NULL,
  command_key text NOT NULL,
  fingerprint text NOT NULL,
  code_mac text NOT NULL,
  delivery text NOT NULL DEFAULT 'pending' CHECK (delivery IN ('pending', 'sent', 'failed')),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  used boolean NOT NULL DEFAULT false,
  UNIQUE (phone, command_key)
);
CREATE INDEX provider_otp_by_phone ON provider_otp_challenges (phone, created_at);
CREATE INDEX provider_otp_by_time ON provider_otp_challenges (created_at);
