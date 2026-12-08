-- 0074: Candidate registration invites for referrals.
-- A secure single-use token is issued when HR generates an offer letter;
-- the candidate opens /register?token=... (no account needed), sets a
-- password, and lands in the self-onboarding flow.

BEGIN;

ALTER TABLE job_referrals
    ADD COLUMN IF NOT EXISTS invite_token      uuid,
    ADD COLUMN IF NOT EXISTS invite_expires_at timestamptz,
    ADD COLUMN IF NOT EXISTS invite_used_at    timestamptz;

CREATE UNIQUE INDEX IF NOT EXISTS job_referrals_invite_token_key
    ON job_referrals(invite_token) WHERE invite_token IS NOT NULL;

COMMIT;
