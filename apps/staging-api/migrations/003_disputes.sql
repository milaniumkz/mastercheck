CREATE TABLE disputes (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES jobs(id),
  version integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'correction', 'resolved')),
  reason text NOT NULL,
  repair_reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX one_active_dispute_per_job ON disputes (job_id) WHERE status <> 'resolved';

ALTER TABLE handovers DROP CONSTRAINT handovers_job_id_key;
ALTER TABLE handovers ADD COLUMN revision integer NOT NULL DEFAULT 1 CHECK (revision > 0);
ALTER TABLE handovers ADD UNIQUE (job_id, revision);
