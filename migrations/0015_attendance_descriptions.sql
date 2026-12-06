-- 0015_attendance_descriptions.sql
-- Attendance revamp: per-day work descriptions + "od" (on duty) work mode.
--   office      → checked in inside the office geofence
--   wfh         → work from home        (description required, lead → hr approval)
--   site_visit  → client site visit     (description required, lead → hr approval)
--   od          → on duty (outdoor official work, tracked by GPS)
--                 (description required, lead → hr approval)
BEGIN;

ALTER TABLE daily_logs ADD COLUMN IF NOT EXISTS work_description text;

-- enum value may already exist on re-run
ALTER TYPE work_mode ADD VALUE IF NOT EXISTS 'od';

-- backfill believable demo descriptions for seeded rows
UPDATE daily_logs SET work_description = 'Working from home — available on calls, Teams and email for all project reviews.'
 WHERE work_mode = 'wfh'::work_mode AND work_description IS NULL;
UPDATE daily_logs SET work_description = 'On-site at client location — installation review, UAT walkthrough and user training session.'
 WHERE work_mode = 'site_visit'::work_mode AND work_description IS NULL;

COMMIT;
