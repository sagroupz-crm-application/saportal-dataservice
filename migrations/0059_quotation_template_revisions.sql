-- 0059_quotation_template_revisions.sql
-- Immutable quotation-template revisions and recoverable lifecycle.
-- Existing quotations and their template snapshots are not modified.
BEGIN;

ALTER TABLE quotation_templates ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'active';
ALTER TABLE quotation_templates ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
ALTER TABLE quotation_templates ADD COLUMN IF NOT EXISTS deleted_by uuid REFERENCES users(id) ON DELETE SET NULL;

-- Before this migration is_active represented availability. Preserve that meaning
-- as inactive, then use is_active=false exclusively for soft deletion going forward.
UPDATE quotation_templates SET status='inactive' WHERE NOT is_active AND deleted_at IS NULL;
UPDATE quotation_templates SET is_active=true WHERE NOT is_active AND deleted_at IS NULL;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='quotation_templates_status_check') THEN
        ALTER TABLE quotation_templates ADD CONSTRAINT quotation_templates_status_check
            CHECK (status IN ('active','inactive'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='quotation_templates_deletion_check') THEN
        ALTER TABLE quotation_templates ADD CONSTRAINT quotation_templates_deletion_check
            CHECK ((is_active AND deleted_at IS NULL) OR (NOT is_active AND deleted_at IS NOT NULL));
    END IF;
END $$;
CREATE INDEX IF NOT EXISTS quotation_templates_workspace_lifecycle_idx
    ON quotation_templates(workspace_id,is_active,status,is_default,updated_at DESC);

CREATE TABLE IF NOT EXISTS quotation_template_versions (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    template_id uuid NOT NULL REFERENCES quotation_templates(id) ON DELETE CASCADE,
    version     integer NOT NULL CHECK (version > 0),
    name        text NOT NULL,
    description text NOT NULL DEFAULT '',
    config      jsonb NOT NULL CHECK (jsonb_typeof(config)='object'),
    created_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE(template_id,version)
);
CREATE INDEX IF NOT EXISTS quotation_template_versions_template_idx
    ON quotation_template_versions(template_id,version DESC);
CREATE INDEX IF NOT EXISTS quotation_template_versions_workspace_idx
    ON quotation_template_versions(workspace_id,template_id,version DESC);

ALTER TABLE quotation_template_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE quotation_template_versions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON quotation_template_versions;
CREATE POLICY workspace_isolation ON quotation_template_versions
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

-- Only the revision that actually exists today can be backfilled. Historical
-- configurations from before this table existed are deliberately not invented.
INSERT INTO quotation_template_versions
    (workspace_id,template_id,version,name,description,config,created_by,created_at)
SELECT workspace_id,id,version,name,description,config,updated_by,updated_at
FROM quotation_templates
ON CONFLICT(template_id,version) DO NOTHING;

COMMIT;
