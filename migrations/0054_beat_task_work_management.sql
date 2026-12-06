-- 0054_beat_task_work_management.sql — Scheduled beat visits, shared tasks,
-- collaboration and exact datetime-based timesheets. Additive and rerun-safe.

BEGIN;

ALTER TABLE beat_plan_items ADD COLUMN IF NOT EXISTS start_at timestamptz;
ALTER TABLE beat_plan_items ADD COLUMN IF NOT EXISTS end_at timestamptz;
ALTER TABLE beat_plan_items ADD COLUMN IF NOT EXISTS reminder_at timestamptz;
ALTER TABLE beat_plan_items ADD COLUMN IF NOT EXISTS reminder_sent_at timestamptz;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='beat_plan_items_time_order') THEN
        ALTER TABLE beat_plan_items ADD CONSTRAINT beat_plan_items_time_order
            CHECK (start_at IS NULL OR end_at IS NULL OR end_at > start_at);
    END IF;
END $$;

CREATE TABLE IF NOT EXISTS beat_tasks (
    id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id                uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    plan_item_id          uuid REFERENCES beat_plan_items(id) ON DELETE SET NULL,
    client_id             uuid REFERENCES clients(id) ON DELETE SET NULL,
    project_id            uuid REFERENCES projects(id) ON DELETE SET NULL,
    title                 text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 240),
    description           text,
    status                text NOT NULL DEFAULT 'todo'
                          CHECK (status IN ('todo','in_progress','blocked','done','cancelled')),
    priority              text NOT NULL DEFAULT 'normal'
                          CHECK (priority IN ('low','normal','high','urgent')),
    labels                text[] NOT NULL DEFAULT '{}',
    start_at              timestamptz,
    due_at                timestamptz,
    estimated_minutes     integer NOT NULL DEFAULT 0 CHECK (estimated_minutes>=0),
    reminder_at           timestamptz,
    reminder_sent_at      timestamptz,
    recurrence            text NOT NULL DEFAULT 'none'
                          CHECK (recurrence IN ('none','daily','weekly','monthly')),
    recurrence_parent_id  uuid REFERENCES beat_tasks(id) ON DELETE SET NULL,
    created_by            uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by            uuid REFERENCES users(id) ON DELETE SET NULL,
    completed_at          timestamptz,
    created_at            timestamptz NOT NULL DEFAULT now(),
    updated_at            timestamptz NOT NULL DEFAULT now(),
    CHECK (due_at IS NULL OR start_at IS NULL OR due_at>=start_at)
);
CREATE INDEX IF NOT EXISTS beat_tasks_org_schedule_idx ON beat_tasks(org_id,start_at,due_at);
CREATE INDEX IF NOT EXISTS beat_tasks_status_idx ON beat_tasks(org_id,status,priority);
CREATE INDEX IF NOT EXISTS beat_tasks_due_reminder_idx ON beat_tasks(reminder_at)
    WHERE reminder_at IS NOT NULL AND reminder_sent_at IS NULL AND status NOT IN ('done','cancelled');

CREATE TABLE IF NOT EXISTS beat_task_assignees (
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id     uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    assigned_by uuid REFERENCES users(id) ON DELETE SET NULL,
    assigned_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(task_id,user_id)
);
CREATE INDEX IF NOT EXISTS beat_task_assignees_user_idx ON beat_task_assignees(user_id,task_id);

CREATE TABLE IF NOT EXISTS beat_task_checklist (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id      uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    title        text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 300),
    position     integer NOT NULL DEFAULT 0,
    completed_at timestamptz,
    completed_by uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beat_task_checklist_task_idx ON beat_task_checklist(task_id,position);

CREATE TABLE IF NOT EXISTS beat_task_comments (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id     uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    author_id   uuid REFERENCES users(id) ON DELETE SET NULL,
    body        text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 10000),
    mentioned   uuid[] NOT NULL DEFAULT '{}',
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beat_task_comments_task_idx ON beat_task_comments(task_id,created_at);

CREATE TABLE IF NOT EXISTS beat_task_reactions (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id    uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    comment_id uuid REFERENCES beat_task_comments(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reaction   text NOT NULL CHECK (reaction IN ('like','love','acknowledged','celebrate')),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS beat_task_reaction_task_unique
    ON beat_task_reactions(task_id,user_id,reaction) WHERE comment_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS beat_task_reaction_comment_unique
    ON beat_task_reactions(comment_id,user_id,reaction) WHERE comment_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS beat_task_attachments (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id      uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    filename     text NOT NULL,
    content_type text NOT NULL DEFAULT 'application/octet-stream',
    size_bytes   bigint CHECK(size_bytes>=0),
    blob_key     text,
    external_url text,
    uploaded_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CHECK (blob_key IS NOT NULL OR external_url IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS beat_task_attachments_task_idx ON beat_task_attachments(task_id,created_at);

CREATE TABLE IF NOT EXISTS beat_task_activity (
    id         bigserial PRIMARY KEY,
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    task_id    uuid NOT NULL REFERENCES beat_tasks(id) ON DELETE CASCADE,
    actor_id   uuid REFERENCES users(id) ON DELETE SET NULL,
    action     text NOT NULL,
    details    jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beat_task_activity_task_idx ON beat_task_activity(task_id,created_at DESC);

ALTER TABLE timesheets ADD COLUMN IF NOT EXISTS beat_task_id uuid;
ALTER TABLE timesheets ADD COLUMN IF NOT EXISTS started_at timestamptz;
ALTER TABLE timesheets ADD COLUMN IF NOT EXISTS ended_at timestamptz;
ALTER TABLE timesheets ADD COLUMN IF NOT EXISTS break_minutes integer NOT NULL DEFAULT 0 CHECK(break_minutes>=0);
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='timesheets_beat_task_id_fkey') THEN
        ALTER TABLE timesheets ADD CONSTRAINT timesheets_beat_task_id_fkey
            FOREIGN KEY(beat_task_id) REFERENCES beat_tasks(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='timesheets_exact_time_order') THEN
        ALTER TABLE timesheets ADD CONSTRAINT timesheets_exact_time_order
            CHECK ((started_at IS NULL AND ended_at IS NULL) OR
                   (started_at IS NOT NULL AND ended_at IS NOT NULL AND ended_at>started_at));
    END IF;
END $$;
ALTER TABLE timesheets DROP CONSTRAINT IF EXISTS timesheets_user_id_project_id_work_date_key;
CREATE UNIQUE INDEX IF NOT EXISTS timesheets_legacy_day_unique
    ON timesheets(user_id,project_id,work_date)
    WHERE beat_task_id IS NULL AND started_at IS NULL;
CREATE INDEX IF NOT EXISTS timesheets_beat_task_idx ON timesheets(beat_task_id,work_date);
CREATE INDEX IF NOT EXISTS timesheets_exact_time_idx ON timesheets(user_id,started_at,ended_at)
    WHERE started_at IS NOT NULL;

DO $$ DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['beat_tasks','beat_task_assignees','beat_task_checklist',
        'beat_task_comments','beat_task_reactions','beat_task_attachments','beat_task_activity'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
        EXECUTE format('DROP POLICY IF EXISTS org_isolation ON %I',t);
        EXECUTE format('CREATE POLICY org_isolation ON %I USING
            (org_in_subtree(org_id,(current_setting(''app.org_id'',true))::uuid))
            WITH CHECK (org_in_subtree(org_id,(current_setting(''app.org_id'',true))::uuid))',t);
    END LOOP;
END $$;

COMMIT;
