-- Administration Phase 1 Part A: persistent account controls and rate history state.
-- Additive and safe on populated databases. No existing rows are removed.
-- Rollback note: drop only the columns/indexes added here after confirming no
-- running application version depends on them; no existing column is renamed.
BEGIN;

ALTER TABLE users
    ADD COLUMN IF NOT EXISTS must_change_password boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS last_login_at timestamptz;

ALTER TABLE expense_rates
    ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true,
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

CREATE INDEX IF NOT EXISTS users_workspace_manager_idx ON users(workspace_id, manager_id);
CREATE INDEX IF NOT EXISTS expense_rates_active_effective_idx ON expense_rates(org_id, vehicle, is_active, effective_from DESC);

COMMIT;
