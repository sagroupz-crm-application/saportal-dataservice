-- 0058_collaboration_notes_lifecycle.sql
-- Versioned rich-text notes and recoverable lifecycle for shared spaces.
-- Additive and rerun-safe; no existing spaces, tasks, members, or business data are removed.
BEGIN;

ALTER TABLE collaboration_spaces ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'active';
ALTER TABLE collaboration_spaces ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE collaboration_spaces ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
ALTER TABLE collaboration_spaces ADD COLUMN IF NOT EXISTS deleted_by uuid REFERENCES users(id) ON DELETE SET NULL;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='collaboration_spaces_status_check') THEN
        ALTER TABLE collaboration_spaces ADD CONSTRAINT collaboration_spaces_status_check
            CHECK (status IN ('active','inactive'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='collaboration_spaces_deletion_check') THEN
        ALTER TABLE collaboration_spaces ADD CONSTRAINT collaboration_spaces_deletion_check
            CHECK ((is_active AND deleted_at IS NULL) OR (NOT is_active AND deleted_at IS NOT NULL));
    END IF;
END $$;
CREATE INDEX IF NOT EXISTS collaboration_spaces_workspace_lifecycle_idx
    ON collaboration_spaces(workspace_id,is_active,status,updated_at DESC);

CREATE TABLE IF NOT EXISTS collaboration_notes (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id          uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    space_id        uuid NOT NULL REFERENCES collaboration_spaces(id) ON DELETE CASCADE,
    title           text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 200),
    content         jsonb NOT NULL CHECK (jsonb_typeof(content)='object'),
    content_text    text NOT NULL CHECK (length(trim(content_text)) BETWEEN 1 AND 200000),
    current_version integer NOT NULL DEFAULT 1 CHECK (current_version >= 1),
    status          text NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive')),
    is_active       boolean NOT NULL DEFAULT true,
    created_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz,
    deleted_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    CHECK ((is_active AND deleted_at IS NULL) OR (NOT is_active AND deleted_at IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS collaboration_notes_space_updated_idx
    ON collaboration_notes(space_id,updated_at DESC);
CREATE INDEX IF NOT EXISTS collaboration_notes_workspace_lifecycle_idx
    ON collaboration_notes(workspace_id,space_id,is_active,status,updated_at DESC);
CREATE INDEX IF NOT EXISTS collaboration_notes_creator_idx
    ON collaboration_notes(workspace_id,created_by,updated_at DESC);

CREATE TABLE IF NOT EXISTS collaboration_note_versions (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    space_id     uuid NOT NULL REFERENCES collaboration_spaces(id) ON DELETE CASCADE,
    note_id      uuid NOT NULL REFERENCES collaboration_notes(id) ON DELETE CASCADE,
    version      integer NOT NULL CHECK (version >= 1),
    title        text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 200),
    content      jsonb NOT NULL CHECK (jsonb_typeof(content)='object'),
    content_text text NOT NULL CHECK (length(trim(content_text)) BETWEEN 1 AND 200000),
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE(note_id,version)
);
CREATE INDEX IF NOT EXISTS collaboration_note_versions_note_idx
    ON collaboration_note_versions(note_id,version DESC);
CREATE INDEX IF NOT EXISTS collaboration_note_versions_workspace_idx
    ON collaboration_note_versions(workspace_id,note_id,version DESC);

DO $$ DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['collaboration_notes','collaboration_note_versions'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
        EXECUTE format('DROP POLICY IF EXISTS workspace_isolation ON %I',t);
        EXECUTE format('CREATE POLICY workspace_isolation ON %I USING
            (workspace_id=current_workspace_id())
            WITH CHECK (workspace_id=current_workspace_id())',t);
    END LOOP;
END $$;

COMMIT;
