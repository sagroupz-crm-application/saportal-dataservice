-- 0007_product_master.sql
-- Product Master: Segment → Vertical → Brand → Items, self-referencing tree.
-- Level 1 = Segment (with Segment Head), 2 = Vertical (with Vertical Head),
-- 3 = Brand, 4 = Item (with item code, unit price, price deviation).
-- Replaces the retired "Targets & Closures" screen in role menus.
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0007_product_master.sql

BEGIN;

CREATE TABLE IF NOT EXISTS product_master (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    parent_id   uuid REFERENCES product_master(id) ON DELETE CASCADE,
    level       smallint NOT NULL CHECK (level BETWEEN 1 AND 4),
    name        text NOT NULL,
    head_name   text,                        -- Segment Head / Vertical Head (levels 1-2)
    item_code       text,                    -- Items only (level 4)
    unit_price      numeric(14,2),           -- Items only (level 4)
    price_deviation numeric(5,2),            -- Items only (level 4): +/- % allowed on list price
    sort_order  integer NOT NULL DEFAULT 0,
    is_active   boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS product_master_parent_idx ON product_master(parent_id);
CREATE INDEX IF NOT EXISTS product_master_org_idx ON product_master(org_id);

-- Roles that granted "targets" now grant "products" (Product Master).
UPDATE roles SET menus = (menus - 'targets') || '["products"]'::jsonb
WHERE menus ? 'targets';

-- ── Seed from CRM develop.xlsx ─────────────────────────────────────────────
-- Resolve the root organization dynamically (works on fresh and live DBs).
CREATE TEMP TABLE _pm_root AS
    SELECT id FROM organizations WHERE parent_id IS NULL ORDER BY created_at LIMIT 1;

-- Segments
INSERT INTO product_master (id, org_id, parent_id, level, name, head_name, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000101', (SELECT id FROM _pm_root), NULL, 1, 'Distribution', 'Murali', 1),
    ('00000000-0000-0000-0000-000000000102', (SELECT id FROM _pm_root), NULL, 1, 'Projects',     'Abu',    2)
ON CONFLICT (id) DO NOTHING;

-- Verticals under Distribution
INSERT INTO product_master (id, org_id, parent_id, level, name, head_name, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000111', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000101', 2, 'Instrumentation', 'Savitha',   1),
    ('00000000-0000-0000-0000-000000000112', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000101', 2, 'Valves',          'Hitheswar', 2),
    ('00000000-0000-0000-0000-000000000113', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000101', 2, 'Water',           'Rajesh',    3),
    ('00000000-0000-0000-0000-000000000114', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000101', 2, 'RDWSD',           'Murali',    4)
ON CONFLICT (id) DO NOTHING;

-- Verticals under Projects
INSERT INTO product_master (id, org_id, parent_id, level, name, head_name, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000121', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000102', 2, 'Project', 'Abu',     1),
    ('00000000-0000-0000-0000-000000000122', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000102', 2, 'Water',   'AGR',     2),
    ('00000000-0000-0000-0000-000000000123', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000102', 2, 'Solar',   'Krishnan',3)
ON CONFLICT (id) DO NOTHING;

-- Brands under Instrumentation / Valves / Water / RDWSD
INSERT INTO product_master (id, org_id, parent_id, level, name, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000211', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000111', 3, 'BCH',        1),
    ('00000000-0000-0000-0000-000000000212', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000111', 3, 'Danfoss',    2),
    ('00000000-0000-0000-0000-000000000213', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000112', 3, 'Valmet',     1),
    ('00000000-0000-0000-0000-000000000214', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000112', 3, 'TLV',        2),
    ('00000000-0000-0000-0000-000000000215', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000112', 3, 'MRV',        3),
    ('00000000-0000-0000-0000-000000000216', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000112', 3, 'Pneumatrol', 4),
    ('00000000-0000-0000-0000-000000000217', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000113', 3, 'Daiki Axis',    1),
    ('00000000-0000-0000-0000-000000000218', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000113', 3, 'Ion Exchange',  2),
    ('00000000-0000-0000-0000-000000000219', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000114', 3, 'OHT',        1)
ON CONFLICT (id) DO NOTHING;

-- Brands under Projects verticals
INSERT INTO product_master (id, org_id, parent_id, level, name, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000221', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000122', 3, 'C&I',     1),
    ('00000000-0000-0000-0000-000000000222', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000122', 3, 'Lab',     2),
    ('00000000-0000-0000-0000-000000000223', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000122', 3, 'Trading', 3),
    ('00000000-0000-0000-0000-000000000224', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000123', 3, 'Trading', 1),
    ('00000000-0000-0000-0000-000000000225', (SELECT id FROM _pm_root), '00000000-0000-0000-0000-000000000123', 3, 'WMS',     2)
ON CONFLICT (id) DO NOTHING;

COMMIT;
