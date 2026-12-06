-- Part D correction: notifications created by automation actions are first-class
-- notification kinds. PostgreSQL enum values must commit before they are used.
-- Rollback: no data-destructive enum removal is provided. The values are inert
-- when the previous identity build is restored.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid='notification_kind'::regtype AND enumlabel='automation') THEN
        ALTER TYPE notification_kind ADD VALUE 'automation';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid='notification_kind'::regtype AND enumlabel='task') THEN
        ALTER TYPE notification_kind ADD VALUE 'task';
    END IF;
END;
$$;
