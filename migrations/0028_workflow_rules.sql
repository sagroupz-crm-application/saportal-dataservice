-- 0028_workflow_rules.sql — visual workflow designer storage (doc §3C).
-- Extra approval steps appended after the built-in value-based matrix:
-- each rule says "for request type X, when amount >= min_amount, an
-- additional approver (specific user or any holder of a role) must sign
-- off, in step_order sequence".
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0028_workflow_rules.sql

BEGIN;

CREATE TABLE IF NOT EXISTS workflow_rules (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id           uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    request_type     text NOT NULL DEFAULT 'opportunity'
                     CHECK (request_type IN ('opportunity','claim','travel','leave')),
    step_order       int NOT NULL DEFAULT 1,
    approver_role    text,                    -- any active user holding this role
    approver_user_id uuid REFERENCES users(id) ON DELETE CASCADE,  -- or a specific person
    min_amount       numeric(14,2),           -- condition: value >= min (NULL = always)
    label            text,                    -- designer display name
    is_active        boolean NOT NULL DEFAULT true,
    created_at       timestamptz NOT NULL DEFAULT now(),
    CHECK (approver_role IS NOT NULL OR approver_user_id IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS workflow_rules_org ON workflow_rules (org_id, request_type, step_order);

COMMIT;
