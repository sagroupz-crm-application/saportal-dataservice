-- 0034_runtime_policy_enforcement.sql
-- Runtime shift evaluation, configurable travel/timesheet workflows and
-- immutable attendance policy snapshots. Existing records retain legacy flow.
BEGIN;

ALTER TABLE workflow_rules DROP CONSTRAINT IF EXISTS workflow_rules_request_type_check;
ALTER TABLE workflow_rules ADD CONSTRAINT workflow_rules_request_type_check
    CHECK (request_type IN ('opportunity','claim','travel','leave','timesheet'));

ALTER TABLE users ADD COLUMN IF NOT EXISTS shift_key text;

ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS shift_key text;
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS scheduled_start_at timestamptz;
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS scheduled_end_at timestamptz;
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS late_minutes integer NOT NULL DEFAULT 0 CHECK (late_minutes >= 0);
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS early_exit_minutes integer NOT NULL DEFAULT 0 CHECK (early_exit_minutes >= 0);
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS gross_hours numeric(7,2) CHECK (gross_hours IS NULL OR gross_hours >= 0);
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS net_hours numeric(7,2) CHECK (net_hours IS NULL OR net_hours >= 0);
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS attendance_status text NOT NULL DEFAULT 'open'
    CHECK (attendance_status IN ('open','present','half_day','insufficient_hours'));
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS policy_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS is_working_day boolean NOT NULL DEFAULT true;
UPDATE daily_logs SET attendance_status = CASE WHEN check_out_at IS NULL THEN 'open' ELSE 'present' END;
CREATE INDEX IF NOT EXISTS daily_logs_org_status_idx ON daily_logs(org_id, day, attendance_status);

ALTER TABLE travel_trips ADD COLUMN IF NOT EXISTS workflow_step integer NOT NULL DEFAULT 0 CHECK (workflow_step >= 0);
CREATE INDEX IF NOT EXISTS travel_trips_workflow_idx ON travel_trips(org_id, status, workflow_step);

CREATE TABLE IF NOT EXISTS timesheet_submissions (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    week_start   date NOT NULL,
    status       text NOT NULL DEFAULT 'submitted' CHECK (status IN ('submitted','approved','rejected')),
    workflow_step integer NOT NULL DEFAULT 0 CHECK (workflow_step >= 0),
    total_hours  numeric(8,2) NOT NULL DEFAULT 0 CHECK (total_hours >= 0),
    submitted_by uuid REFERENCES users(id) ON DELETE SET NULL,
    submitted_at timestamptz NOT NULL DEFAULT now(),
    decided_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    decided_at   timestamptz,
    remarks      text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, user_id, week_start),
    CHECK (EXTRACT(ISODOW FROM week_start) = 1)
);
CREATE INDEX IF NOT EXISTS timesheet_submissions_pending_idx
    ON timesheet_submissions(org_id, status, workflow_step, week_start);
ALTER TABLE timesheets ADD COLUMN IF NOT EXISTS submission_id uuid REFERENCES timesheet_submissions(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS timesheets_submission_idx ON timesheets(submission_id);

ALTER TABLE timesheet_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE timesheet_submissions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON timesheet_submissions;
CREATE POLICY workspace_isolation ON timesheet_submissions
    USING (workspace_id = current_workspace_id())
    WITH CHECK (workspace_id = current_workspace_id());

COMMIT;
