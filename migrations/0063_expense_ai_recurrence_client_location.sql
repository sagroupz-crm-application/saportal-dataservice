-- 0063_expense_ai_recurrence_client_location.sql
-- Reviewable recurring expense schedules and immutable client/location snapshots.
-- Additive and rerun-safe. Existing expenses and claims are retained.
BEGIN;

ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client_id uuid REFERENCES clients(id) ON DELETE SET NULL;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client_name_snapshot text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client_address text;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client_lat double precision;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client_lng double precision;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS recurrence_id uuid;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS occurrence_date date;

CREATE TABLE IF NOT EXISTS recurring_expenses (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id          uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name            text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 200),
    frequency       text NOT NULL CHECK (frequency IN ('daily','weekly','monthly','yearly')),
    interval_count  integer NOT NULL DEFAULT 1 CHECK (interval_count BETWEEN 1 AND 52),
    start_date      date NOT NULL,
    next_run_on     date NOT NULL,
    end_date        date,
    template        jsonb NOT NULL,
    is_active       boolean NOT NULL DEFAULT true,
    last_generated_on date,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz,
    deleted_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    CHECK (end_date IS NULL OR end_date >= start_date),
    CHECK (jsonb_typeof(template)='object'),
    CHECK ((deleted_at IS NULL AND deleted_by IS NULL) OR deleted_at IS NOT NULL)
);

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_recurrence_id_fkey') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_recurrence_id_fkey
            FOREIGN KEY (recurrence_id) REFERENCES recurring_expenses(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='expenses_client_coordinates_check') THEN
        ALTER TABLE expenses ADD CONSTRAINT expenses_client_coordinates_check
            CHECK ((client_lat IS NULL AND client_lng IS NULL) OR
                   (client_lat BETWEEN -90 AND 90 AND client_lng BETWEEN -180 AND 180));
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS expenses_recurrence_occurrence_uidx
    ON expenses(recurrence_id,occurrence_date) WHERE recurrence_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS recurring_expenses_due_idx
    ON recurring_expenses(user_id,next_run_on) WHERE is_active;
CREATE INDEX IF NOT EXISTS expenses_client_idx ON expenses(client_id) WHERE client_id IS NOT NULL;

ALTER TABLE recurring_expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE recurring_expenses FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS org_isolation ON recurring_expenses;
CREATE POLICY org_isolation ON recurring_expenses
    USING (org_in_subtree(org_id,current_setting('app.org_id',true)::uuid))
    WITH CHECK (org_in_subtree(org_id,current_setting('app.org_id',true)::uuid));

COMMIT;
