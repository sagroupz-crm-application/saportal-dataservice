-- Bug report notifications: new notification kind for the Report & Bug tracker.
BEGIN;

ALTER TYPE notification_kind ADD VALUE IF NOT EXISTS 'bug_report';

COMMIT;
