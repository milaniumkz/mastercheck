ALTER TABLE inspections DROP CONSTRAINT inspections_status_check;
ALTER TABLE inspections ADD CHECK (status IN ('reserved', 'paid', 'assigned', 'completed', 'cancelled'));
ALTER TABLE inspections DROP CONSTRAINT inspections_job_id_key;
ALTER TABLE inspections DROP CONSTRAINT inspections_slot_id_key;
CREATE UNIQUE INDEX inspections_active_job ON inspections (job_id) WHERE status <> 'cancelled';
CREATE UNIQUE INDEX inspections_active_slot ON inspections (slot_id) WHERE status <> 'cancelled';

CREATE TABLE inspection_schedule_events (
  id uuid PRIMARY KEY,
  inspection_id uuid NOT NULL REFERENCES inspections(id),
  actor_id uuid NOT NULL REFERENCES accounts(id),
  previous_slot text NOT NULL,
  next_slot text,
  recorded_at timestamptz NOT NULL DEFAULT now()
);
