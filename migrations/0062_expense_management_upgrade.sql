-- 0062_expense_management_upgrade.sql
-- Standalone/manual expenses, auditable mileage metadata and claim comments.
-- Additive and rerun-safe: existing expenses, claims and approvals are retained.
BEGIN;

ALTER TABLE expenses DROP CONSTRAINT IF EXISTS expenses_link_check;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS vehicle vehicle_type;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS distance_source text NOT NULL DEFAULT 'legacy';
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS merchant text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS currency text NOT NULL DEFAULT 'INR';
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS payment_mode text NOT NULL DEFAULT 'personal_cash_card';
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS purpose text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS start_location text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS end_location text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS route_stops jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS round_trip boolean NOT NULL DEFAULT false;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS deleted_by uuid REFERENCES users(id) ON DELETE SET NULL;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_distance_source_check') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_distance_source_check
            CHECK (distance_source IN ('legacy','gps_live','manual','route'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_currency_check') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_currency_check
            CHECK (currency ~ '^[A-Z]{3}$');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_route_stops_check') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_route_stops_check
            CHECK (jsonb_typeof(route_stops)='array');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_soft_delete_check') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_soft_delete_check
            CHECK ((is_active AND deleted_at IS NULL) OR (NOT is_active AND deleted_at IS NOT NULL));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS expenses_user_unclaimed_idx
    ON expenses(user_id,spent_on,is_active) WHERE is_active;
CREATE INDEX IF NOT EXISTS expenses_org_manual_idx
    ON expenses(org_id,user_id,spent_on DESC)
    WHERE visit_id IS NULL AND trip_id IS NULL AND is_active;

CREATE TABLE IF NOT EXISTS claim_comments (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    claim_id    uuid NOT NULL REFERENCES claims(id) ON DELETE CASCADE,
    user_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    body        text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 4000),
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS claim_comments_claim_created_idx
    ON claim_comments(claim_id,created_at);
ALTER TABLE claim_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE claim_comments FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS org_isolation ON claim_comments;
CREATE POLICY org_isolation ON claim_comments
    USING (org_in_subtree(org_id,current_setting('app.org_id',true)::uuid))
    WITH CHECK (org_in_subtree(org_id,current_setting('app.org_id',true)::uuid));

COMMIT;
