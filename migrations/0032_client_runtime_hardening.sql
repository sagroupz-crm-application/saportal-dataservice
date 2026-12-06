-- 0032_client_runtime_hardening.sql
-- Runtime state for client-defined opportunity workflows and numbering.
BEGIN;

ALTER TABLE projects ADD COLUMN IF NOT EXISTS workflow_step int NOT NULL DEFAULT 0;

-- Opportunity numbers are unique inside a client's internal organization,
-- not globally across unrelated client workspaces.
DROP INDEX IF EXISTS projects_opp_number_key;
CREATE UNIQUE INDEX IF NOT EXISTS projects_org_opp_number_key
    ON projects(org_id, opportunity_number) WHERE opportunity_number IS NOT NULL;

CREATE TABLE IF NOT EXISTS opportunity_number_counters (
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    prefix text NOT NULL,
    next_number int NOT NULL DEFAULT 1,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(org_id, prefix)
);

-- Existing and newly cloned client administrators receive Client Setup.
UPDATE roles
SET menus = CASE WHEN menus ? 'client-setup' THEN menus
                 ELSE menus || '["client-setup"]'::jsonb END,
    updated_at = now()
WHERE base_role IN ('super_admin','hr_admin');

-- All extension definitions remain explicitly owned by their workspace.
UPDATE field_definitions fd
SET workspace_id = o.workspace_id
FROM organizations o
WHERE o.id = fd.org_id AND fd.workspace_id IS NULL;

COMMIT;
