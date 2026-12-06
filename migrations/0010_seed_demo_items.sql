-- 0010_seed_demo_items.sql
-- Demo data so the full opportunity flow can be tested end to end:
--   * employee codes for all demo users (drives the opportunity number)
--   * items (level 4) with item code, unit price, price deviation under
--     every seeded brand
--   * hierarchy: manager mapped to verticals, leads mapped to verticals,
--     employees mapped to segment + vertical (drives the approval matrix)
--   * reports-to chain so approvals have a fallback
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0010_seed_demo_items.sql

BEGIN;

-- ── Employee codes (resolved by name so this is safe to re-run) ────────────
UPDATE users SET employee_code = '001' WHERE name = 'Super Admin';
UPDATE users SET employee_code = '100' WHERE name = 'Suresh Manager';
UPDATE users SET employee_code = '110' WHERE name = 'Karthik Lead';
UPDATE users SET employee_code = '111' WHERE name = 'Latha Lead';
UPDATE users SET employee_code = '130' WHERE name = 'admin user';
UPDATE users SET employee_code = '131' WHERE name = 'Anitha Rao';
UPDATE users SET employee_code = '132' WHERE name = 'Bala Kumar';
UPDATE users SET employee_code = '133' WHERE name = 'Chandru Vel';
UPDATE users SET employee_code = '134' WHERE name = 'Divya Sri';

-- Reports-to chain: salespeople -> leads -> manager.
UPDATE users SET manager_id = (SELECT id FROM users WHERE name = 'Karthik Lead')
 WHERE name IN ('admin user', 'Anitha Rao', 'Bala Kumar');
UPDATE users SET manager_id = (SELECT id FROM users WHERE name = 'Latha Lead')
 WHERE name IN ('Chandru Vel', 'Divya Sri');
UPDATE users SET manager_id = (SELECT id FROM users WHERE name = 'Suresh Manager')
 WHERE name IN ('Karthik Lead', 'Latha Lead');

-- ── Items under each brand ─────────────────────────────────────────────────
-- BCH (Instrumentation)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000311', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000211'), '00000000-0000-0000-0000-000000000211', 4, 'Pressure Transmitter PT-100',    'BCH-PT-100', 18500.00,  5.00, 1),
    ('00000000-0000-0000-0000-000000000312', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000211'), '00000000-0000-0000-0000-000000000211', 4, 'Temperature Controller TC-7',    'BCH-TC-7',   12400.00,  5.00, 2),
    ('00000000-0000-0000-0000-000000000313', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000211'), '00000000-0000-0000-0000-000000000211', 4, 'Level Switch LS-20',             'BCH-LS-20',   6800.00,  7.50, 3)
ON CONFLICT (id) DO NOTHING;

-- Danfoss (Instrumentation)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000321', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000212'), '00000000-0000-0000-0000-000000000212', 4, 'VFD Drive FC-302 7.5kW',         'DAN-FC302-7', 52000.00,  4.00, 1),
    ('00000000-0000-0000-0000-000000000322', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000212'), '00000000-0000-0000-0000-000000000212', 4, 'VFD Drive FC-302 15kW',        'DAN-FC302-15', 89500.00,  4.00, 2),
    ('00000000-0000-0000-0000-000000000323', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000212'), '00000000-0000-0000-0000-000000000212', 4, 'Pressure Switch MBC-5000',     'DAN-MBC-5K',   3400.00,  6.00, 3)
ON CONFLICT (id) DO NOTHING;

-- Valmet (Valves)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000331', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000213'), '00000000-0000-0000-0000-000000000213', 4, 'Control Valve DN50 PN16',      'VAL-DN50',    46500.00,  5.00, 1),
    ('00000000-0000-0000-0000-000000000332', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000213'), '00000000-0000-0000-0000-000000000213', 4, 'Control Valve DN80 PN16',      'VAL-DN80',    62300.00,  5.00, 2),
    ('00000000-0000-0000-0000-000000000333', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000213'), '00000000-0000-0000-0000-000000000213', 4, 'Ball Valve DN25 SS316',        'VAL-BV-25',    4200.00,  8.00, 3)
ON CONFLICT (id) DO NOTHING;

-- TLV (Valves)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000341', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000214'), '00000000-0000-0000-0000-000000000214', 4, 'Steam Trap J3X',               'TLV-J3X',      2900.00,  6.00, 1),
    ('00000000-0000-0000-0000-000000000342', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000214'), '00000000-0000-0000-0000-000000000214', 4, 'Steam Trap J5X',               'TLV-J5X',      4150.00,  6.00, 2),
    ('00000000-0000-0000-0000-000000000343', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000214'), '00000000-0000-0000-0000-000000000214', 4, 'Condensate Pump GT-10',        'TLV-GT10',    18700.00,  5.00, 3)
ON CONFLICT (id) DO NOTHING;

-- MRV (Valves)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000351', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000215'), '00000000-0000-0000-0000-000000000215', 4, 'Safety Relief Valve SR-200',   'MRV-SR200',    9800.00,  5.00, 1),
    ('00000000-0000-0000-0000-000000000352', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000215'), '00000000-0000-0000-0000-000000000215', 4, 'Safety Relief Valve SR-350',   'MRV-SR350',   15600.00,  5.00, 2)
ON CONFLICT (id) DO NOTHING;

-- Pneumatrol (Valves)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000361', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000216'), '00000000-0000-0000-0000-000000000216', 4, 'Solenoid Valve SK7303',        'PNE-SK7303',   5600.00,  7.00, 1),
    ('00000000-0000-0000-0000-000000000362', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000216'), '00000000-0000-0000-0000-000000000216', 4, 'Pneumatic Cylinder 63mm',      'PNE-CYL-63',   7400.00,  7.00, 2)
ON CONFLICT (id) DO NOTHING;

-- Daiki Axis (Water)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000371', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000217'), '00000000-0000-0000-0000-000000000217', 4, 'Sewage Treatment Unit AX-50',  'DAI-AX50',   285000.00,  3.00, 1),
    ('00000000-0000-0000-0000-000000000372', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000217'), '00000000-0000-0000-0000-000000000217', 4, 'Grease Trap GT-02',            'DAI-GT02',     9500.00,  5.00, 2)
ON CONFLICT (id) DO NOTHING;

-- Ion Exchange (Water)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000381', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000218'), '00000000-0000-0000-0000-000000000218', 4, 'RO Plant 1000 LPH',            'IX-RO-1K',   420000.00,  3.00, 1),
    ('00000000-0000-0000-0000-000000000382', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000218'), '00000000-0000-0000-0000-000000000218', 4, 'Water Softener WS-500',        'IX-WS-500',    68000.00,  4.00, 2),
    ('00000000-0000-0000-0000-000000000383', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000218'), '00000000-0000-0000-0000-000000000218', 4, 'DM Plant DM-200',              'IX-DM-200',   156000.00,  4.00, 3)
ON CONFLICT (id) DO NOTHING;

-- OHT (RDWSD)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-000000000391', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000219'), '00000000-0000-0000-0000-000000000219', 4, 'Clarifier Mechanism CL-12',    'OHT-CL12',    240000.00,  3.50, 1),
    ('00000000-0000-0000-0000-000000000392', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000219'), '00000000-0000-0000-0000-000000000219', 4, 'Aerator Bridge AB-08',         'OHT-AB08',    115000.00,  3.50, 2)
ON CONFLICT (id) DO NOTHING;

-- C&I / Lab / Trading / WMS (Projects)
INSERT INTO product_master (id, org_id, parent_id, level, name, item_code, unit_price, price_deviation, sort_order) VALUES
    ('00000000-0000-0000-0000-0000000003A1', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000221'), '00000000-0000-0000-0000-000000000221', 4, 'PLC Panel CP-1000',            'CI-CP1000',   380000.00,  3.00, 1),
    ('00000000-0000-0000-0000-0000000003A2', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000222'), '00000000-0000-0000-0000-000000000222', 4, 'pH Analyzer PA-600',           'LAB-PA600',    45000.00,  5.00, 1),
    ('00000000-0000-0000-0000-0000000003A3', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000222'), '00000000-0000-0000-0000-000000000222', 4, 'TDS Meter TM-210',             'LAB-TM210',     7800.00,  5.00, 2),
    ('00000000-0000-0000-0000-0000000003A4', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000223'), '00000000-0000-0000-0000-000000000223', 4, 'GI Pipe 100mm (per length)',   'TRD-GI-100',    3200.00,  8.00, 1),
    ('00000000-0000-0000-0000-0000000003A5', (SELECT org_id FROM product_master WHERE id = '00000000-0000-0000-0000-000000000225'), '00000000-0000-0000-0000-000000000225', 4, 'Weighbridge 60T',              'WMS-60T',    950000.00,  2.00, 1)
ON CONFLICT (id) DO NOTHING;

-- ── Hierarchy mappings (drive the approval matrix) ─────────────────────────
-- Suresh Manager heads the two Distribution verticals + Projects segment.
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Suresh Manager'
  AND pm.name IN ('Instrumentation', 'Valves', 'Projects')
  AND pm.level IN (1, 2)
ON CONFLICT DO NOTHING;

-- Karthik Lead: Instrumentation + Valves. Latha Lead: Water vertical.
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Karthik Lead' AND pm.name IN ('Instrumentation', 'Valves') AND pm.level = 2
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Latha Lead' AND pm.name = 'Water' AND pm.level = 2
ON CONFLICT DO NOTHING;

-- Employees: one segment + one vertical each.
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'admin user' AND ((pm.name = 'Distribution' AND pm.level = 1) OR (pm.name = 'Instrumentation' AND pm.level = 2))
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Anitha Rao' AND ((pm.name = 'Distribution' AND pm.level = 1) OR (pm.name = 'Valves' AND pm.level = 2))
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Bala Kumar' AND ((pm.name = 'Distribution' AND pm.level = 1) OR (pm.name = 'Water' AND pm.level = 2))
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Chandru Vel' AND ((pm.name = 'Projects' AND pm.level = 1) OR (pm.name = 'Water' AND pm.level = 2))
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes (user_id, node_id, org_id)
SELECT u.id, pm.id, u.org_id FROM users u, product_master pm
WHERE u.name = 'Divya Sri' AND ((pm.name = 'Projects' AND pm.level = 1) OR (pm.name = 'Solar' AND pm.level = 2))
ON CONFLICT DO NOTHING;

COMMIT;
