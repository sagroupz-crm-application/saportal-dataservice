-- 0011_opportunity_remarks.sql
-- Chat-style history on opportunities: anyone working the opportunity can
-- post remarks; together with the stage history this gives the full
-- trackable history of the opportunity.
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0011_opportunity_remarks.sql

BEGIN;

CREATE TABLE IF NOT EXISTS opportunity_remarks (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES projects(id)     ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id)        ON DELETE CASCADE,
    body       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS opportunity_remarks_project_idx
    ON opportunity_remarks(project_id, created_at);

COMMIT;
