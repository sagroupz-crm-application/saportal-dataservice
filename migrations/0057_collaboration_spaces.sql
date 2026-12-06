-- 0057_collaboration_spaces.sql
-- Shared workspaces group existing Beat tasks without duplicating work records.
-- Additive and rerun-safe; no business records are removed.
BEGIN;

CREATE TABLE IF NOT EXISTS collaboration_spaces (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    name         text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    purpose      text CHECK (purpose IS NULL OR length(purpose) <= 2000),
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS collaboration_spaces_workspace_name_key
    ON collaboration_spaces(workspace_id,lower(name));
CREATE INDEX IF NOT EXISTS collaboration_spaces_workspace_updated_idx
    ON collaboration_spaces(workspace_id,updated_at DESC);

CREATE TABLE IF NOT EXISTS collaboration_space_members (
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    space_id     uuid NOT NULL REFERENCES collaboration_spaces(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role         text NOT NULL DEFAULT 'member' CHECK (role IN ('owner','member')),
    added_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(space_id,user_id)
);
CREATE INDEX IF NOT EXISTS collaboration_space_members_user_idx
    ON collaboration_space_members(workspace_id,user_id,space_id);
CREATE UNIQUE INDEX IF NOT EXISTS collaboration_space_one_owner_key
    ON collaboration_space_members(space_id) WHERE role='owner';

CREATE TABLE IF NOT EXISTS collaboration_space_tasks (
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    space_id     uuid NOT NULL REFERENCES collaboration_spaces(id) ON DELETE CASCADE,
    task_id      uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    linked_by    uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(space_id,task_id)
);
CREATE INDEX IF NOT EXISTS collaboration_space_tasks_task_idx
    ON collaboration_space_tasks(task_id,space_id);
CREATE INDEX IF NOT EXISTS collaboration_space_tasks_workspace_idx
    ON collaboration_space_tasks(workspace_id,space_id,created_at DESC);

DO $$ DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['collaboration_spaces','collaboration_space_members','collaboration_space_tasks'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
        EXECUTE format('DROP POLICY IF EXISTS workspace_isolation ON %I',t);
        EXECUTE format('CREATE POLICY workspace_isolation ON %I USING
            (workspace_id=current_workspace_id())
            WITH CHECK (workspace_id=current_workspace_id())',t);
    END LOOP;
END $$;

-- Collaboration follows the existing Beat & Tasks role grant. Administrators
-- can revoke it independently per role without altering spaces or tasks.
UPDATE roles
SET menus = COALESCE(menus,'[]'::jsonb) || '["collaboration"]'::jsonb,
    updated_at = now()
WHERE COALESCE(menus,'[]'::jsonb) ? 'beat-plans'
  AND NOT COALESCE(menus,'[]'::jsonb) ? 'collaboration';

COMMIT;
