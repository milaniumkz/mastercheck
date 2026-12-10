ALTER TABLE disputes DROP CONSTRAINT disputes_status_check;
ALTER TABLE disputes ADD CHECK (status IN ('open', 'correction', 'awaiting_agreement', 'return_review', 'resolved'));
ALTER TABLE payments DROP CONSTRAINT payments_status_check;
ALTER TABLE payments ADD CHECK (status IN ('pending', 'paid', 'return_pending', 'partially_refunded', 'refunded'));

CREATE TABLE partial_acceptance_proposals (
  id uuid PRIMARY KEY,
  dispute_id uuid NOT NULL REFERENCES disputes(id),
  specialist_id uuid NOT NULL REFERENCES accounts(id),
  accepted_tiyn bigint NOT NULL CHECK (accepted_tiyn > 0),
  reason text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'declined', 'accepted')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX one_pending_partial_proposal ON partial_acceptance_proposals (dispute_id) WHERE status = 'pending';
CREATE UNIQUE INDEX one_accepted_partial_proposal ON partial_acceptance_proposals (dispute_id) WHERE status = 'accepted';

ALTER TABLE acceptances ADD COLUMN accepted_tiyn bigint;
ALTER TABLE acceptances ADD COLUMN commission_tiyn bigint;
ALTER TABLE acceptances ADD COLUMN partial_proposal_id uuid UNIQUE REFERENCES partial_acceptance_proposals(id);

UPDATE acceptances AS a SET accepted_tiyn = e.total_tiyn, commission_tiyn = e.commission_tiyn
FROM estimates AS e WHERE e.id = a.estimate_id;

ALTER TABLE acceptances ALTER COLUMN accepted_tiyn SET NOT NULL;
ALTER TABLE acceptances ALTER COLUMN commission_tiyn SET NOT NULL;
ALTER TABLE acceptances ADD CHECK (accepted_tiyn > 0 AND commission_tiyn BETWEEN 0 AND accepted_tiyn);
