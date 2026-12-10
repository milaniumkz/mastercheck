CREATE TABLE payment_bank_operations (
  payment_id uuid PRIMARY KEY REFERENCES payments(id),
  operation_id text NOT NULL,
  organization_id text NOT NULL,
  registered_by uuid NOT NULL REFERENCES accounts(id),
  registered_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, operation_id)
);

CREATE TABLE payment_bank_reconciliations (
  event_id uuid PRIMARY KEY REFERENCES payment_events(event_id),
  payment_id uuid NOT NULL UNIQUE REFERENCES payment_bank_operations(payment_id),
  reviewer_id uuid NOT NULL REFERENCES accounts(id),
  reconciled_at timestamptz NOT NULL DEFAULT now()
);
