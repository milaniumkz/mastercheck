ALTER TABLE accounts DROP CONSTRAINT accounts_operator_role_check;
ALTER TABLE accounts ADD CHECK (operator_role IN ('moderator', 'finance_sender', 'finance_reviewer', 'inspector', 'support'));

CREATE TABLE refund_reviews (
  dispute_id uuid PRIMARY KEY REFERENCES disputes(id),
  reviewer_id uuid NOT NULL REFERENCES accounts(id),
  reason text NOT NULL,
  reviewed_at timestamptz NOT NULL DEFAULT now()
);
