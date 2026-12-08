-- 0069_announcements.sql
-- Company announcements feed: birthdays, wedding anniversaries, work
-- anniversaries, appreciation posts and achievements — all shown on the
-- Announcements page. The notification service runs a daily scheduler that
-- auto-posts birthday/anniversary entries and notifies employees by email.
-- Everything is configurable per workspace via announcement_settings.
BEGIN;

-- Employee dates that drive the reminders.
ALTER TABLE users ADD COLUMN IF NOT EXISTS date_of_birth  date;
ALTER TABLE users ADD COLUMN IF NOT EXISTS wedding_date   date;
ALTER TABLE users ADD COLUMN IF NOT EXISTS date_of_joining date;

CREATE TYPE announcement_type AS ENUM
    ('birthday', 'anniversary', 'work_anniversary', 'appreciation', 'achievement');

-- The feed. Manual posts (appreciation/achievement) and auto posts
-- (birthday/anniversary/work_anniversary) share one table; auto posts set
-- source='auto' + auto_key so the scheduler never duplicates a day.
CREATE TABLE IF NOT EXISTS announcements (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id   uuid NOT NULL,
    org_id         uuid NOT NULL,
    type           announcement_type NOT NULL,
    title          text NOT NULL DEFAULT '',
    message        text NOT NULL DEFAULT '',
    subject_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
    posted_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    source         text NOT NULL DEFAULT 'manual' CHECK (source IN ('manual','auto')),
    auto_key       text NOT NULL DEFAULT '',
    is_active      boolean NOT NULL DEFAULT true,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, type, auto_key)
);

CREATE INDEX IF NOT EXISTS announcements_feed_idx
    ON announcements (workspace_id, is_active, created_at DESC);

-- Per-workspace configuration (admin-editable): which reminder types are on
-- and at what local hour the daily scheduler runs.
CREATE TABLE IF NOT EXISTS announcement_settings (
    workspace_id uuid PRIMARY KEY,
    birthday_enabled         boolean NOT NULL DEFAULT true,
    anniversary_enabled      boolean NOT NULL DEFAULT true,
    work_anniversary_enabled boolean NOT NULL DEFAULT true,
    remind_hour              integer NOT NULL DEFAULT 9 CHECK (remind_hour BETWEEN 0 AND 23),
    updated_at               timestamptz NOT NULL DEFAULT now()
);

COMMIT;

-- Announcements page is visible to every role that can see the dashboard.
UPDATE roles SET menus = menus || '"announcements"'::jsonb
WHERE NOT menus @> '"announcements"'::jsonb
  AND menus @> '"dashboard"'::jsonb;
