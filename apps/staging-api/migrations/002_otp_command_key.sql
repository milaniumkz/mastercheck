ALTER TABLE otp_challenges ADD COLUMN command_key text;
UPDATE otp_challenges SET command_key = id::text;
ALTER TABLE otp_challenges ALTER COLUMN command_key SET NOT NULL;
ALTER TABLE otp_challenges ADD UNIQUE (phone, command_key);
