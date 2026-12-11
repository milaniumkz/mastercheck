ALTER TABLE estimates
  ADD COLUMN terms jsonb NOT NULL DEFAULT '{}'::jsonb
  CHECK (jsonb_typeof(terms) = 'object');
