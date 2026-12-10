ALTER TABLE disputes DROP CONSTRAINT disputes_status_check;
ALTER TABLE disputes ADD CHECK (status IN ('open', 'correction', 'return_review', 'resolved'));
ALTER TABLE jobs DROP CONSTRAINT jobs_status_check;
ALTER TABLE jobs ADD CHECK (status IN ('draft', 'assigned', 'estimate_agreed', 'paid', 'in_progress', 'handover', 'accepted', 'cancelled'));
ALTER TABLE payments DROP CONSTRAINT payments_status_check;
ALTER TABLE payments ADD CHECK (status IN ('pending', 'paid', 'return_pending', 'refunded'));

CREATE TABLE refunds (
  id uuid PRIMARY KEY,
  payment_id uuid NOT NULL UNIQUE REFERENCES payments(id),
  dispute_id uuid NOT NULL UNIQUE REFERENCES disputes(id),
  requested_by uuid NOT NULL REFERENCES accounts(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  reason text NOT NULL,
  status text NOT NULL CHECK (status IN ('return_pending', 'confirmed'))
);

CREATE TABLE refund_events (
  id uuid PRIMARY KEY,
  refund_id uuid NOT NULL UNIQUE REFERENCES refunds(id),
  confirmed_by uuid NOT NULL REFERENCES accounts(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  confirmed_at timestamptz NOT NULL DEFAULT now()
);
