CREATE TABLE order_photos (
  id uuid PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES jobs(id),
  uploaded_by uuid NOT NULL REFERENCES accounts(id),
  handover_id uuid UNIQUE REFERENCES handovers(id),
  report_id uuid UNIQUE REFERENCES inspection_reports(id),
  content bytea NOT NULL CHECK (octet_length(content) BETWEEN 1 AND 1048576),
  CHECK (num_nonnulls(handover_id, report_id) = 1)
);
