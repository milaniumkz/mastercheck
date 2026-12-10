ALTER TABLE accounts DROP CONSTRAINT accounts_operator_role_check;
ALTER TABLE accounts ADD CHECK (operator_role IN ('moderator', 'finance_sender', 'finance_reviewer', 'inspector'));

CREATE TABLE inspection_quotes (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES jobs(id),
  expires_at timestamptz NOT NULL,
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  slot_ids text[] NOT NULL
);

CREATE TABLE inspections (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL UNIQUE REFERENCES jobs(id),
  quote_id uuid NOT NULL UNIQUE REFERENCES inspection_quotes(id),
  estimate_id uuid NOT NULL REFERENCES estimates(id),
  slot_id text NOT NULL UNIQUE,
  invoice_id uuid NOT NULL UNIQUE,
  inspector_id uuid REFERENCES accounts(id),
  version integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'reserved' CHECK (status IN ('reserved', 'paid', 'assigned', 'completed'))
);

CREATE TABLE inspection_payment_events (
  id uuid PRIMARY KEY,
  inspection_id uuid NOT NULL UNIQUE REFERENCES inspections(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  confirmed_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE inspection_reports (
  id uuid PRIMARY KEY,
  inspection_id uuid NOT NULL UNIQUE REFERENCES inspections(id),
  submitted_by uuid NOT NULL REFERENCES accounts(id),
  version integer NOT NULL DEFAULT 1,
  result text NOT NULL CHECK (result IN ('report', 'nonconformance_act')),
  contents jsonb NOT NULL
);
