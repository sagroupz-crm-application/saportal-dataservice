-- Allow the stable dynamic approver storage levels introduced by 0042.
-- Existing values remain valid; project approval rows are not modified.
BEGIN;

ALTER TABLE projects DROP CONSTRAINT IF EXISTS projects_approval_level_check;
ALTER TABLE projects ADD CONSTRAINT projects_approval_level_check CHECK (
    approval_level IS NULL OR (
        length(approval_level) <= 300
        AND approval_level ~ '^(vertical_head|business_head|extended|auto_approve|role|person|reporting_manager|org_unit_manager|hierarchy_level)(:.+)?$'
    )
) NOT VALID;
ALTER TABLE projects VALIDATE CONSTRAINT projects_approval_level_check;

COMMIT;
