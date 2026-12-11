CREATE TABLE job_chat_messages (
  seq bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES jobs (id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES accounts (id),
  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX job_chat_recent_idx ON job_chat_messages (job_id, seq DESC);
