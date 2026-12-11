ALTER TABLE applications DROP CONSTRAINT applications_status_check;
ALTER TABLE applications ADD CHECK (status IN ('draft', 'review', 'changes', 'approved'));
ALTER TABLE applications ADD COLUMN requested_changes text;

CREATE TABLE application_review_notes (
  application_id uuid NOT NULL REFERENCES applications(id),
  version integer NOT NULL,
  moderator_id uuid NOT NULL REFERENCES accounts(id),
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (application_id, version)
);
