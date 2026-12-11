ALTER TABLE jobs ADD COLUMN created_at timestamptz;
ALTER TABLE jobs ALTER COLUMN created_at SET DEFAULT now();

CREATE INDEX jobs_customer_list ON jobs (customer_id, COALESCE(created_at, '-infinity'::timestamptz) DESC, id DESC);
CREATE INDEX jobs_specialist_list ON jobs (specialist_id, COALESCE(created_at, '-infinity'::timestamptz) DESC, id DESC);
