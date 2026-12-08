-- 0075: Remove wedding-anniversary feature (birthday and work anniversary stay).
-- Drops the column, the settings toggle, and any auto-generated wedding
-- announcements still in the feed.

BEGIN;

ALTER TABLE users DROP COLUMN IF EXISTS wedding_date;
ALTER TABLE announcement_settings DROP COLUMN IF EXISTS anniversary_enabled;
DELETE FROM announcements WHERE type = 'anniversary';

COMMIT;
