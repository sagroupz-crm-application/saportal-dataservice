-- 0012: Product Master heads picked from the users table
-- Segment / Vertical heads were free text; now they reference users(id) so
-- heads are real users (approval routing, reports, analytics all match up).

BEGIN;

ALTER TABLE product_master
    ADD COLUMN head_user_id uuid;

ALTER TABLE product_master
    ADD CONSTRAINT product_master_head_user_id_fkey
    FOREIGN KEY (head_user_id) REFERENCES users(id) ON DELETE SET NULL;

-- Backfill: match existing head_name to a user by name (case-insensitive).
UPDATE product_master pm
SET head_user_id = u.id
FROM users u
WHERE pm.head_user_id IS NULL
  AND pm.head_name IS NOT NULL
  AND lower(trim(pm.head_name)) = lower(trim(u.first_name || ' ' || u.last_name));

-- Display cache stays: keep head_name in sync going forward via trigger so
-- old consumers (reports) keep working.
CREATE OR REPLACE FUNCTION sync_product_head_name() RETURNS trigger AS $$
BEGIN
    IF NEW.head_user_id IS NULL THEN
        NEW.head_name := NULL;
    ELSE
        SELECT u.first_name || ' ' || u.last_name INTO NEW.head_name
        FROM users u WHERE u.id = NEW.head_user_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_product_head_name
BEFORE INSERT OR UPDATE OF head_user_id ON product_master
FOR EACH ROW EXECUTE FUNCTION sync_product_head_name();

COMMIT;
