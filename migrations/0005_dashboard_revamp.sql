-- 0005_dashboard_revamp.sql — closed amount on won opportunities and sales
-- analytics support.
-- Safe to run once on a database that has 0001–0004 applied.

BEGIN;

ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS closed_amount numeric(14,2),
    ADD COLUMN IF NOT EXISTS closed_at     timestamptz;

ALTER TABLE stage_change_requests
    ADD COLUMN IF NOT EXISTS closed_amount numeric(14,2);

-- Backfill: opportunities already sitting on a won/lost stage.
UPDATE projects p
SET closed_amount = COALESCE(p.closed_amount, p.target_value),
    closed_at     = COALESCE(p.closed_at, p.updated_at)
FROM stage_master sm
WHERE p.stage_id = sm.id AND sm.outcome = 'won';

UPDATE projects p
SET closed_at = COALESCE(p.closed_at, p.updated_at)
FROM stage_master sm
WHERE p.stage_id = sm.id AND sm.outcome = 'lost';

CREATE INDEX IF NOT EXISTS projects_closed_at ON projects (closed_at) WHERE closed_at IS NOT NULL;

COMMIT;
