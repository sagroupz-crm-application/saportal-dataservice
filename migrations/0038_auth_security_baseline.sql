BEGIN;

-- Persistent controls for account lockout and authenticator-app MFA.
-- Secrets are encrypted by the identity service before being stored.
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS failed_login_attempts integer NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS locked_until timestamptz,
    ADD COLUMN IF NOT EXISTS mfa_secret_encrypted text,
    ADD COLUMN IF NOT EXISTS mfa_enabled boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS mfa_confirmed_at timestamptz;

ALTER TABLE users
    DROP CONSTRAINT IF EXISTS users_failed_login_attempts_nonnegative;
ALTER TABLE users
    ADD CONSTRAINT users_failed_login_attempts_nonnegative CHECK (failed_login_attempts >= 0);

CREATE INDEX IF NOT EXISTS users_locked_until_idx ON users (locked_until) WHERE locked_until IS NOT NULL;

COMMIT;
