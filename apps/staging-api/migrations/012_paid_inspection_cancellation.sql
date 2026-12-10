ALTER TABLE inspections DROP CONSTRAINT inspections_status_check;
ALTER TABLE inspections ADD CHECK (status IN ('reserved', 'paid', 'assigned', 'completed', 'cancellation_pending', 'cancelled'));
ALTER TABLE bank_event_ids DROP CONSTRAINT bank_event_ids_kind_check;
ALTER TABLE bank_event_ids ADD CHECK (kind IN ('work_payment', 'inspection_payment', 'work_refund', 'inspection_refund'));

CREATE TABLE inspection_refunds (
  id uuid PRIMARY KEY,
  inspection_id uuid NOT NULL UNIQUE REFERENCES inspections(id),
  amount_tiyn bigint NOT NULL CHECK (amount_tiyn > 0),
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'return_pending', 'confirmed')),
  requested_by uuid NOT NULL REFERENCES accounts(id),
  registered_by uuid REFERENCES accounts(id),
  confirmed_by uuid REFERENCES accounts(id),
  event_id uuid UNIQUE REFERENCES bank_event_ids(id),
  requested_at timestamptz NOT NULL DEFAULT now(),
  confirmed_at timestamptz
);
