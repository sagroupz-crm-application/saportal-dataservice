-- 0056_account_360.sql
-- Customer workspace navigation and lookup indexes. Business data is preserved.
BEGIN;

CREATE INDEX IF NOT EXISTS projects_customer_org_idx
    ON projects(customer_org_id, created_at DESC);
CREATE INDEX IF NOT EXISTS beat_tasks_project_idx
    ON beat_tasks(project_id, status);

-- Account 360 follows the existing Opportunities grant. Administrators can
-- revoke it independently per role without changing any customer records.
UPDATE roles
SET menus = COALESCE(menus,'[]'::jsonb) || '["accounts"]'::jsonb,
    updated_at = now()
WHERE COALESCE(menus,'[]'::jsonb) ? 'opportunities'
  AND NOT COALESCE(menus,'[]'::jsonb) ? 'accounts';

COMMIT;
