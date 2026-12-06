-- 0026_enterprise_notifications.sql — extend notification_kind for the
-- enterprise alert layer: attendance decisions and leave decisions become
-- first-class notifiable events (in-app + email via the notification mailer).
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0026_enterprise_notifications.sql

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'notification_kind'::regtype AND enumlabel = 'attendance_approval') THEN
        ALTER TYPE notification_kind ADD VALUE 'attendance_approval';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'notification_kind'::regtype AND enumlabel = 'leave_status') THEN
        ALTER TYPE notification_kind ADD VALUE 'leave_status';
    END IF;
END $$;
