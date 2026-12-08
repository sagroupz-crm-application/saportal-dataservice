-- 0076: password-reset OTP delivery (email + WhatsApp/SMS webhook) and SSO identities.
CREATE TABLE IF NOT EXISTS password_reset_otps (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  otp_hash    text NOT NULL,
  expires_at  timestamptz NOT NULL,
  consumed_at timestamptz,
  attempts    int NOT NULL DEFAULT 0,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_password_reset_otps_user ON password_reset_otps (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS sso_identities (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider         text NOT NULL CHECK (provider IN ('google', 'microsoft')),
  provider_subject text NOT NULL,
  email            text NOT NULL,
  created_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_subject)
);
CREATE UNIQUE INDEX IF NOT EXISTS sso_identities_user_provider ON sso_identities (user_id, provider);
