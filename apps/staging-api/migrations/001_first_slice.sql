CREATE TABLE accounts (
  id uuid PRIMARY KEY,
  phone text NOT NULL UNIQUE,
  operator_role text CHECK (operator_role IN ('moderator', 'finance_sender', 'finance_reviewer'))
);

CREATE TABLE otp_challenges (
  id uuid PRIMARY KEY,
  phone text NOT NULL,
  expires_at timestamptz NOT NULL,
  attempts integer NOT NULL DEFAULT 0,
  used boolean NOT NULL DEFAULT false
);

CREATE TABLE sessions (
  token_hash text PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES accounts(id),
  expires_at timestamptz NOT NULL
);

CREATE TABLE applications (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL UNIQUE REFERENCES accounts(id),
  version integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'review', 'approved')),
  identity_confirmed boolean NOT NULL DEFAULT false,
  work_ids text[] NOT NULL DEFAULT '{}',
  portfolio jsonb NOT NULL DEFAULT '[]'
);

CREATE TABLE category_approvals (
  account_id uuid NOT NULL REFERENCES accounts(id),
  category_id text NOT NULL,
  moderator_id uuid NOT NULL REFERENCES accounts(id),
  PRIMARY KEY (account_id, category_id),
  CHECK (account_id <> moderator_id)
);

CREATE TABLE jobs (
  id uuid PRIMARY KEY,
  customer_id uuid NOT NULL REFERENCES accounts(id),
  specialist_id uuid REFERENCES accounts(id),
  category_id text NOT NULL,
  version integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN (
    'draft', 'assigned', 'estimate_agreed', 'paid', 'in_progress', 'handover', 'accepted'
  )),
  dispute_open boolean NOT NULL DEFAULT false,
  details jsonb NOT NULL,
  CHECK (customer_id <> specialist_id)
);

CREATE TABLE estimates (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES jobs(id),
  version integer NOT NULL CHECK (version > 0),
  works jsonb NOT NULL,
  total_tiyn bigint NOT NULL CHECK (total_tiyn BETWEEN 1 AND 9007199254740991),
  rate_bps integer NOT NULL CHECK (rate_bps BETWEEN 0 AND 10000),
  commission_tiyn bigint NOT NULL CHECK (commission_tiyn BETWEEN 0 AND total_tiyn),
  UNIQUE (job_id, version)
);

CREATE TABLE estimate_consents (
  estimate_id uuid NOT NULL REFERENCES estimates(id),
  account_id uuid NOT NULL REFERENCES accounts(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (estimate_id, account_id)
);

CREATE TABLE payments (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL UNIQUE REFERENCES jobs(id),
  estimate_id uuid NOT NULL UNIQUE REFERENCES estimates(id),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid'))
);

CREATE TABLE payment_events (
  event_id uuid PRIMARY KEY,
  payment_id uuid NOT NULL UNIQUE REFERENCES payments(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  received_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE handovers (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL UNIQUE REFERENCES jobs(id),
  note text NOT NULL,
  evidence_ids jsonb NOT NULL
);

CREATE TABLE acceptances (
  job_id uuid PRIMARY KEY REFERENCES jobs(id),
  estimate_id uuid NOT NULL REFERENCES estimates(id),
  customer_id uuid NOT NULL REFERENCES accounts(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE payouts (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL UNIQUE REFERENCES acceptances(job_id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  version integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'transfer_submitted', 'confirmed'))
);

CREATE TABLE synthetic_bank_transfers (
  bank_reference text PRIMARY KEY,
  payout_id uuid NOT NULL UNIQUE REFERENCES payouts(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  sender_id uuid NOT NULL REFERENCES accounts(id),
  recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE payout_confirmations (
  payout_id uuid PRIMARY KEY REFERENCES payouts(id),
  bank_reference text NOT NULL UNIQUE REFERENCES synthetic_bank_transfers(bank_reference),
  reviewer_id uuid NOT NULL REFERENCES accounts(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE command_receipts (
  actor_id uuid NOT NULL REFERENCES accounts(id),
  command_key text NOT NULL,
  fingerprint text NOT NULL,
  result jsonb NOT NULL,
  PRIMARY KEY (actor_id, command_key)
);
