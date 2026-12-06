-- 0065_bug_reports.sql
-- In-app bug reporting & tracking. Any user can report a bug on any screen;
-- managers/super_admin triage (assign, change status), reporters track progress
-- and comment. Soft delete via is_active/deleted_at like the rest of the app.
BEGIN;

CREATE TABLE IF NOT EXISTS bug_reports (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    title           text NOT NULL CHECK (char_length(title) BETWEEN 3 AND 200),
    description     text NOT NULL CHECK (char_length(description) BETWEEN 10 AND 5000),
    module          text NOT NULL DEFAULT 'general' CHECK (char_length(module) <= 80),
    severity        text NOT NULL DEFAULT 'medium' CHECK (severity IN ('low','medium','high','critical')),
    status          text NOT NULL DEFAULT 'open' CHECK (status IN ('open','in_progress','resolved','closed')),
    page_url        text NOT NULL DEFAULT '' CHECK (char_length(page_url) <= 300),
    reporter_id     uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    assignee_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    resolution_note text NOT NULL DEFAULT '' CHECK (char_length(resolution_note) <= 2000),
    is_active       boolean NOT NULL DEFAULT true,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz,
    deleted_by      uuid REFERENCES users(id) ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS bug_reports_workspace_status_idx
    ON bug_reports(workspace_id, status, severity, created_at DESC);
CREATE INDEX IF NOT EXISTS bug_reports_workspace_reporter_idx
    ON bug_reports(workspace_id, reporter_id, created_at DESC);
CREATE INDEX IF NOT EXISTS bug_reports_workspace_assignee_idx
    ON bug_reports(workspace_id, assignee_id) WHERE assignee_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS bug_comments (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    bug_id     uuid NOT NULL REFERENCES bug_reports(id) ON DELETE CASCADE,
    author_id  uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    comment    text NOT NULL CHECK (char_length(comment) BETWEEN 1 AND 2000),
    is_active  boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS bug_comments_bug_idx
    ON bug_comments(bug_id, created_at);

-- Trigger: keep updated_at current on bug status/edit changes.
CREATE OR REPLACE FUNCTION bug_reports_touch_updated_at() RETURNS trigger AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS bug_reports_touch ON bug_reports;
CREATE TRIGGER bug_reports_touch
    BEFORE UPDATE ON bug_reports
    FOR EACH ROW EXECUTE FUNCTION bug_reports_touch_updated_at();

-- Demo seed (idempotent; safe to re-run). Scoped to the demo admin's workspace.
INSERT INTO bug_reports (workspace_id, title, description, module, severity, status, page_url, reporter_id, assignee_id, resolution_note, created_at, updated_at)
SELECT (SELECT workspace_id FROM users WHERE email = 'admin@saportal.local' ORDER BY created_at LIMIT 1),
       v.title, v.description, v.module, v.severity, v.status, v.page_url,
       u.id, a.id, v.resolution_note, now() - v.age, now() - v.age + interval '2 hours'
FROM (VALUES
    ('Dashboard KPI cards show stale counts', 'The opportunity count on the sales dashboard does not refresh after a new opportunity is added until the page is hard-refreshed.', 'dashboard', 'high', 'in_progress', '/dashboard', '', interval '3 days'),
    ('Leave balance goes negative after HR rejection', 'When HR rejects a leave request the balance stays deducted. Reproduced twice on the demo workspace.', 'leaves', 'critical', 'open', '/leaves', '', interval '1 day'),
    ('Export CSV on visits exports all rows', 'Expected only the filtered rows to export, but the CSV always contains every visit in the period.', 'visits', 'medium', 'resolved', '/visits', 'Fixed: export now respects the active grid filters. Released in build v4.', interval '6 days'),
    ('Beat plan drawer does not clear previous assignee', 'Opening the drawer for a second beat keeps the assignee from the first beat selected.', 'beat-plans', 'low', 'closed', '/beat-plans', 'Drawer state reset added; verified on staging.', interval '12 days'),
    ('Notification bell badge count is wrong', 'The unread counter on the bell shows 9 even after marking everything as read.', 'notifications', 'high', 'open', '/notifications', '', interval '8 hours')
) AS v(title, description, module, severity, status, page_url, resolution_note, age)
CROSS JOIN LATERAL (SELECT id FROM users WHERE email = 'admin@saportal.local' ORDER BY created_at LIMIT 1) u
LEFT JOIN LATERAL (SELECT id FROM users WHERE email <> 'admin@saportal.local' AND is_active ORDER BY created_at LIMIT 1) a ON v.status IN ('in_progress','resolved','closed')
WHERE NOT EXISTS (SELECT 1 FROM bug_reports b WHERE b.title = v.title)
LIMIT 5;

-- Every role can report and track bugs; append the menu key where an explicit
-- role menu grant exists so navigation and path guards do not block the page.
UPDATE roles SET menus = menus || '"bugs"'::jsonb WHERE NOT menus @> '"bugs"'::jsonb;

COMMIT;
