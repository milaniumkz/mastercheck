CREATE TABLE bank_event_ids (
  id uuid PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('work_payment', 'inspection_payment', 'work_refund')),
  recorded_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO bank_event_ids (id, kind)
SELECT event_id, 'work_payment' FROM payment_events
UNION ALL
SELECT id, 'inspection_payment' FROM inspection_payment_events
UNION ALL
SELECT id, 'work_refund' FROM refund_events;
