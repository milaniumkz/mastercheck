CREATE TABLE order_reviews (
  job_id uuid PRIMARY KEY REFERENCES acceptances(job_id),
  rating smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
  comment text NOT NULL CHECK (char_length(comment) <= 1000)
);
