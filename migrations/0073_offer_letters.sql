-- 0073: Offer letter generation for referrals (Phase 4 — recruitment)
-- HR generates a PDF offer letter when a referral reaches 'selected'.

BEGIN;

ALTER TABLE job_referrals
    ADD COLUMN IF NOT EXISTS offer_details       jsonb,
    ADD COLUMN IF NOT EXISTS offer_file_key      text,
    ADD COLUMN IF NOT EXISTS offer_file_name     text,
    ADD COLUMN IF NOT EXISTS offer_generated_at  timestamptz,
    ADD COLUMN IF NOT EXISTS offer_generated_by  uuid REFERENCES users(id);

COMMENT ON COLUMN job_referrals.offer_details IS 'JSON: {ctc_annual, joining_date, notes, location} captured at generation time';

COMMIT;
