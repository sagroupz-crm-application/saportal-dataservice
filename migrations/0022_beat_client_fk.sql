-- 0022_beat_client_fk.sql — beat_plan_items.client_id must reference the
-- clients master table (visits.client_id points there), not organizations.

BEGIN;

ALTER TABLE beat_plan_items DROP CONSTRAINT beat_plan_items_client_id_fkey;
ALTER TABLE beat_plan_items ADD CONSTRAINT beat_plan_items_client_id_fkey
    FOREIGN KEY (client_id) REFERENCES clients(id) ON DELETE CASCADE;

COMMIT;
