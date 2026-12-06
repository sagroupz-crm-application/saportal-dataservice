-- 0008_user_hierarchy.sql
-- Sales hierarchy: MD -> Manager -> Lead -> Employee.
--   * users.employee_code      - HR-assigned employee code (globally unique)
--   * user_role + 'md','employee' base roles
--   * user_product_nodes       - maps users to Product Master segments (level 1)
--     and verticals (level 2):
--       manager -> heads segments and/or verticals (many-to-many)
--       lead    -> mapped to verticals (one lead many verticals, one vertical many leads)
--       employee-> one segment + one vertical
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0008_user_hierarchy.sql

-- New base roles. NOTE: enum values must be committed before they can be
-- used, so this happens in its own transaction.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'user_role'::regtype AND enumlabel = 'md') THEN
        ALTER TYPE user_role ADD VALUE 'md';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'user_role'::regtype AND enumlabel = 'employee') THEN
        ALTER TYPE user_role ADD VALUE 'employee';
    END IF;
END $$;

BEGIN;

ALTER TABLE users ADD COLUMN IF NOT EXISTS employee_code text;
CREATE UNIQUE INDEX IF NOT EXISTS users_employee_code_key
    ON users (lower(employee_code)) WHERE employee_code IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_product_nodes (
    user_id    uuid NOT NULL REFERENCES users(id)      ON DELETE CASCADE,
    node_id    uuid NOT NULL REFERENCES product_master(id) ON DELETE CASCADE,
    org_id     uuid NOT NULL REFERENCES organizations(id)  ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, node_id)
);
CREATE INDEX IF NOT EXISTS user_product_nodes_node_idx ON user_product_nodes(node_id);

-- Default roles for the two new hierarchy levels
INSERT INTO roles (name, description, base_role, menus, is_system) VALUES
('MD', 'Managing Director - top of the sales hierarchy', 'md',
 '["dashboard","attendance","visits","timesheets","opportunities","products","trips","claims","reports","notifications"]', true),
('Employee', 'Sales / field executive', 'employee',
 '["dashboard","attendance","visits","timesheets","opportunities","trips","claims","reports","notifications"]', true)
ON CONFLICT (name) DO NOTHING;

COMMIT;
