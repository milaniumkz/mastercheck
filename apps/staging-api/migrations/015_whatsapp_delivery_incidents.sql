CREATE TABLE whatsapp_delivery_incidents (
  id uuid PRIMARY KEY,
  kind text NOT NULL CHECK (kind = 'authentication_delivery'),
  failures integer NOT NULL DEFAULT 1 CHECK (failures > 0),
  opened_at timestamptz NOT NULL DEFAULT now(),
  last_failed_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz
);
CREATE UNIQUE INDEX one_open_whatsapp_delivery_incident
ON whatsapp_delivery_incidents (kind) WHERE resolved_at IS NULL;
