-- seed_demo.sql — demo dataset for SA Portal (single company, no tenant).
-- Hierarchy: Suresh (manager) → Latha & Karthik (leads) → Anitha, Bala,
-- Chandru, Divya (sales executives). All demo users share password Demo@123.
-- Idempotent: fixed UUIDs + NOT EXISTS guards; safe to re-run.
-- Requires 0001–0005 applied.

BEGIN;

-- Resolve the root organization dynamically — the demo data attaches to
-- whatever root already exists (e.g. your company org). If the database has
-- no root at all, create the default SA Group root first.
INSERT INTO organizations (id, name, parent_id)
SELECT '00000000-0000-0000-0000-000000000001', 'SA Group', NULL
WHERE NOT EXISTS (SELECT 1 FROM organizations WHERE parent_id IS NULL)
ON CONFLICT (id) DO NOTHING;

CREATE TEMP TABLE _seed_root ON COMMIT DROP AS
SELECT id FROM organizations WHERE parent_id IS NULL ORDER BY created_at LIMIT 1;

-- ── Sub-organizations ──────────────────────────────────────────────────────
INSERT INTO organizations (id, name, parent_id) VALUES
    ('00000000-0000-0000-0000-000000000011', 'SA North', (SELECT id FROM _seed_root)),
    ('00000000-0000-0000-0000-000000000012', 'SA South', (SELECT id FROM _seed_root))
ON CONFLICT (id) DO NOTHING;

-- ── Users: manager → leads → executives (password: Demo@123) ───────────────
INSERT INTO users (id, org_id, name, first_name, last_name, username, email, mobile, role, role_id, manager_id, vehicle, password_hash) VALUES
    ('00000000-0000-0000-0000-000000000021', (SELECT id FROM _seed_root), 'Suresh Manager', 'Suresh', 'Manager', 'suresh', 'suresh@saportal.local', '9000000001', 'manager', (SELECT id FROM roles WHERE base_role = 'manager' LIMIT 1), NULL, NULL, crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000022', (SELECT id FROM _seed_root), 'Latha Lead', 'Latha', 'Lead', 'latha', 'latha@saportal.local', '9000000002', 'lead', (SELECT id FROM roles WHERE base_role = 'lead' LIMIT 1), '00000000-0000-0000-0000-000000000021', NULL, crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000023', (SELECT id FROM _seed_root), 'Karthik Lead', 'Karthik', 'Lead', 'karthik', 'karthik@saportal.local', '9000000003', 'lead', (SELECT id FROM roles WHERE base_role = 'lead' LIMIT 1), '00000000-0000-0000-0000-000000000021', NULL, crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000024', (SELECT id FROM _seed_root), 'Anitha Rao', 'Anitha', 'Rao', 'anitha', 'anitha@saportal.local', '9000000004', 'marketing_user', (SELECT id FROM roles WHERE base_role = 'marketing_user' LIMIT 1), '00000000-0000-0000-0000-000000000022', 'two_wheeler', crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000025', (SELECT id FROM _seed_root), 'Bala Kumar', 'Bala', 'Kumar', 'bala', 'bala@saportal.local', '9000000005', 'marketing_user', (SELECT id FROM roles WHERE base_role = 'marketing_user' LIMIT 1), '00000000-0000-0000-0000-000000000022', 'car', crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000026', (SELECT id FROM _seed_root), 'Chandru Vel', 'Chandru', 'Vel', 'chandru', 'chandru@saportal.local', '9000000006', 'marketing_user', (SELECT id FROM roles WHERE base_role = 'marketing_user' LIMIT 1), '00000000-0000-0000-0000-000000000023', 'two_wheeler', crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))),
    ('00000000-0000-0000-0000-000000000027', (SELECT id FROM _seed_root), 'Divya Sri', 'Divya', 'Sri', 'divya', 'divya@saportal.local', '9000000007', 'marketing_user', (SELECT id FROM roles WHERE base_role = 'marketing_user' LIMIT 1), '00000000-0000-0000-0000-000000000023', 'car', crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf')))
ON CONFLICT (id) DO NOTHING;

-- ── Opportunities across the pipeline (18) ─────────────────────────────────
INSERT INTO projects (id, org_id, customer_org_id, name, description, target_value,
                      tentative_close_date, stage_id, lead_source_user_id, created_by,
                      created_at, closed_amount, closed_at, status)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.customer::uuid, v.name, v.descr,
       v.target::numeric,
       CURRENT_DATE + v.tent_days::int,
       (SELECT id FROM stage_master WHERE name = v.stage),
       v.src::uuid, v.src::uuid,
       now() - (v.created_days || ' days')::interval,
       CASE WHEN v.stage = 'Closed' THEN v.closed_amt::numeric END,
       CASE WHEN v.stage IN ('Closed', 'Rejected') THEN now() - (v.closed_days || ' days')::interval END,
       'active'
FROM (VALUES
    ('00000000-0000-0000-0000-000000000101', 'L&T Valves Annual Contract', '00000000-0000-0000-0000-000000000011', 'Closed',        '850000',  '00000000-0000-0000-0000-000000000024', '300', '820000',  '280', '15',  'Annual valves supply contract renewal'),
    ('00000000-0000-0000-0000-000000000102', 'L&T Pumps Retrofit',         (SELECT id FROM _seed_root), 'Closed',        '520000',  '00000000-0000-0000-0000-000000000025', '260', '500000',  '240', '20',  'Retrofit of pump skids at plant 2'),
    ('00000000-0000-0000-0000-000000000103', 'SA North HVAC Supply',       '00000000-0000-0000-0000-000000000011', 'Closed',        '1200000', '00000000-0000-0000-0000-000000000026', '210', '1150000', '180', '10',  'HVAC units for new facility'),
    ('00000000-0000-0000-0000-000000000104', 'SA South Motors Order',      '00000000-0000-0000-0000-000000000012', 'Closed',        '300000',  '00000000-0000-0000-0000-000000000027', '150', '300000',  '120', '25',  'IE3 motors batch order'),
    ('00000000-0000-0000-0000-000000000105', 'L&T Spares Package',         (SELECT id FROM _seed_root), 'Closed',        '150000',  '00000000-0000-0000-0000-000000000024', '90',  '145000',  '60',  '30',  'Quarterly spares package'),
    ('00000000-0000-0000-0000-000000000106', 'SA North Automation Panel',  '00000000-0000-0000-0000-000000000011', 'Closed',        '640000',  '00000000-0000-0000-0000-000000000026', '45',  '640000',  '20',  '12',  'PLC automation panel build'),
    ('00000000-0000-0000-0000-000000000107', 'SA South Conveyor Line',     '00000000-0000-0000-0000-000000000012', 'Rejected',      '400000',  '00000000-0000-0000-0000-000000000025', '180', NULL,      '150', NULL,  'Lost to incumbent vendor on price'),
    ('00000000-0000-0000-0000-000000000108', 'L&T Electricals Bundle',     (SELECT id FROM _seed_root), 'Rejected',      '275000',  '00000000-0000-0000-0000-000000000027', '100', NULL,      '70',  NULL,  'Project postponed by customer'),
    ('00000000-0000-0000-0000-000000000109', 'SA South Piping Job',        '00000000-0000-0000-0000-000000000012', 'Rejected',      '180000',  '00000000-0000-0000-0000-000000000024', '60',  NULL,      '30',  NULL,  'Budget cut this quarter'),
    ('00000000-0000-0000-0000-000000000110', 'L&T Gearbox Supply',         (SELECT id FROM _seed_root), 'Negotiation',   '950000',  '00000000-0000-0000-0000-000000000024', '75',  NULL,      NULL,  '30',  'Final price negotiation underway'),
    ('00000000-0000-0000-0000-000000000111', 'SA North Compressors',       '00000000-0000-0000-0000-000000000011', 'Negotiation',   '480000',  '00000000-0000-0000-0000-000000000025', '50',  NULL,      NULL,  '25',  'Two screw compressors + dryer'),
    ('00000000-0000-0000-0000-000000000112', 'SA South Sensors Deal',      '00000000-0000-0000-0000-000000000012', 'Negotiation',   '220000',  '00000000-0000-0000-0000-000000000026', '35',  NULL,      NULL,  '20',  'Proximity sensors for line 3'),
    ('00000000-0000-0000-0000-000000000113', 'L&T Bearings Contract',      (SELECT id FROM _seed_root), 'Proposal Sent', '380000',  '00000000-0000-0000-0000-000000000027', '28',  NULL,      NULL,  '45',  'Annual bearings rate contract'),
    ('00000000-0000-0000-0000-000000000114', 'SA North Tools Supply',      '00000000-0000-0000-0000-000000000011', 'Proposal Sent', '260000',  '00000000-0000-0000-0000-000000000026', '21',  NULL,      NULL,  '40',  'Cutting tools monthly supply'),
    ('00000000-0000-0000-0000-000000000115', 'SA South Lubricants',        '00000000-0000-0000-0000-000000000012', 'Proposal Sent', '90000',   '00000000-0000-0000-0000-000000000025', '14',  NULL,      NULL,  '35',  'Industrial lubricants trial order'),
    ('00000000-0000-0000-0000-000000000116', 'L&T Fasteners Annual',       (SELECT id FROM _seed_root), 'Qualified',     '175000',  '00000000-0000-0000-0000-000000000024', '10',  NULL,      NULL,  '60',  'High-tensile fasteners annual need'),
    ('00000000-0000-0000-0000-000000000117', 'SA North Belts Order',       '00000000-0000-0000-0000-000000000011', 'Qualified',     '130000',  '00000000-0000-0000-0000-000000000027', '7',   NULL,      NULL,  '55',  'Conveyor belts replacement cycle'),
    ('00000000-0000-0000-0000-000000000118', 'SA South New Plant Enquiry', '00000000-0000-0000-0000-000000000012', 'Client Visit',  '700000',  '00000000-0000-0000-0000-000000000026', '4',   NULL,      NULL,  '90',  'New plant equipment enquiry after visit'),
    ('00000000-0000-0000-0000-000000000119', 'L&T Service AMC',            (SELECT id FROM _seed_root), 'Created',       '60000',   '00000000-0000-0000-0000-000000000025', '1',   NULL,      NULL,  '75',  'Annual maintenance contract enquiry')
) AS v(id, name, customer, stage, target, src, created_days, closed_amt, closed_days, tent_days, descr)
WHERE NOT EXISTS (SELECT 1 FROM projects p WHERE p.id = v.id::uuid);

-- ── Members: executive + their lead on each demo opportunity ───────────────
INSERT INTO project_members (project_id, user_id, org_id, role)
SELECT p.id, p.lead_source_user_id, p.org_id, u.role
FROM projects p JOIN users u ON u.id = p.lead_source_user_id
WHERE p.lead_source_user_id IN ('00000000-0000-0000-0000-000000000024','00000000-0000-0000-0000-000000000025','00000000-0000-0000-0000-000000000026','00000000-0000-0000-0000-000000000027')
ON CONFLICT DO NOTHING;

INSERT INTO project_members (project_id, user_id, org_id, role)
SELECT p.id, u.manager_id, p.org_id, 'lead'
FROM projects p JOIN users u ON u.id = p.lead_source_user_id
WHERE u.manager_id IS NOT NULL
  AND p.lead_source_user_id IN ('00000000-0000-0000-0000-000000000024','00000000-0000-0000-0000-000000000025','00000000-0000-0000-0000-000000000026','00000000-0000-0000-0000-000000000027')
ON CONFLICT DO NOTHING;

-- ── Contacts on a few opportunities ────────────────────────────────────────
INSERT INTO opportunity_contacts (id, org_id, project_id, name, email, mobile, role, dept, created_by) VALUES
    ('00000000-0000-0000-0000-000000000201', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000101', 'Ravi Prakash', 'ravi.prakash@lnt.example', '9811100001', 'Decision Maker', 'Purchase', '00000000-0000-0000-0000-000000000024'),
    ('00000000-0000-0000-0000-000000000202', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000101', 'Meena Iyer', 'meena.iyer@lnt.example', '9811100002', 'Influencer', 'Engineering', '00000000-0000-0000-0000-000000000024'),
    ('00000000-0000-0000-0000-000000000203', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000110', 'Arvind Rao', 'arvind.rao@lnt.example', '9811100003', 'Decision Maker', 'Maintenance', '00000000-0000-0000-0000-000000000024'),
    ('00000000-0000-0000-0000-000000000204', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000110', 'Kavya Menon', 'kavya.menon@lnt.example', '9811100004', 'Commercial', 'Finance', '00000000-0000-0000-0000-000000000024'),
    ('00000000-0000-0000-0000-000000000205', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000113', 'Deepak Shah', 'deepak.shah@lnt.example', '9811100005', 'Decision Maker', 'Purchase', '00000000-0000-0000-0000-000000000027'),
    ('00000000-0000-0000-0000-000000000206', (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000118', 'Priya Nair', 'priya.nair@sasouth.example', '9811100006', 'Plant Head', 'Operations', '00000000-0000-0000-0000-000000000026')
ON CONFLICT (id) DO NOTHING;

-- ── A pending stage-change request (lead approval demo) ────────────────────
INSERT INTO stage_change_requests (id, org_id, project_id, requested_by, from_stage_id, to_stage_id, remark, closed_amount)
SELECT '00000000-0000-0000-0000-000000000301', p.org_id, p.id,
       '00000000-0000-0000-0000-000000000024',
       (SELECT id FROM stage_master WHERE name = 'Negotiation'),
       (SELECT id FROM stage_master WHERE name = 'Closed'),
       'PO received by mail — please approve closure', 900000
FROM projects p WHERE p.id = '00000000-0000-0000-0000-000000000110'
  AND NOT EXISTS (SELECT 1 FROM stage_change_requests s WHERE s.id = '00000000-0000-0000-0000-000000000301');

-- ── Quarterly targets for the executives ───────────────────────────────────
INSERT INTO targets (id, org_id, user_id, title, period_start, period_end, target_amount, created_by)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.uid::uuid, 'Quarterly sales target',
       date_trunc('quarter', CURRENT_DATE)::date,
       (date_trunc('quarter', CURRENT_DATE) + interval '3 months - 1 day')::date,
       v.amount::numeric, '00000000-0000-0000-0000-000000000021'
FROM (VALUES
    ('00000000-0000-0000-0000-000000000401', '00000000-0000-0000-0000-000000000024', '1000000'),
    ('00000000-0000-0000-0000-000000000402', '00000000-0000-0000-0000-000000000025', '900000'),
    ('00000000-0000-0000-0000-000000000403', '00000000-0000-0000-0000-000000000026', '1100000'),
    ('00000000-0000-0000-0000-000000000404', '00000000-0000-0000-0000-000000000027', '800000')
) AS v(id, uid, amount)
WHERE NOT EXISTS (SELECT 1 FROM targets t WHERE t.id = v.id::uuid);

-- ── Closures for won opportunities ─────────────────────────────────────────
INSERT INTO closures (org_id, user_id, project_id, title, value, closed_on)
SELECT p.org_id, p.lead_source_user_id, p.id, p.name, p.closed_amount, p.closed_at::date
FROM projects p
WHERE p.closed_amount IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM closures c WHERE c.project_id = p.id);

-- ── Attendance (last 3 days, office check-in/out) ──────────────────────────
INSERT INTO daily_logs (id, org_id, user_id, day, work_mode, check_in_at, check_out_at, total_km)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.uid::uuid,
       CURRENT_DATE - v.doff::int, 'office',
       (CURRENT_DATE - v.doff::int) + time '09:30',
       (CURRENT_DATE - v.doff::int) + time '18:15',
       12.5
FROM (VALUES
    ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000024', '0'),
    ('00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000024', '1'),
    ('00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000024', '2'),
    ('00000000-0000-0000-0000-000000000504', '00000000-0000-0000-0000-000000000025', '0'),
    ('00000000-0000-0000-0000-000000000505', '00000000-0000-0000-0000-000000000025', '1'),
    ('00000000-0000-0000-0000-000000000506', '00000000-0000-0000-0000-000000000025', '2'),
    ('00000000-0000-0000-0000-000000000507', '00000000-0000-0000-0000-000000000026', '0'),
    ('00000000-0000-0000-0000-000000000508', '00000000-0000-0000-0000-000000000026', '1'),
    ('00000000-0000-0000-0000-000000000509', '00000000-0000-0000-0000-000000000026', '2'),
    ('00000000-0000-0000-0000-000000000510', '00000000-0000-0000-0000-000000000027', '0'),
    ('00000000-0000-0000-0000-000000000511', '00000000-0000-0000-0000-000000000027', '1'),
    ('00000000-0000-0000-0000-000000000512', '00000000-0000-0000-0000-000000000027', '2')
) AS v(id, uid, doff)
WHERE NOT EXISTS (SELECT 1 FROM daily_logs d WHERE d.id = v.id::uuid);

-- ── Field visits linked to those attendance days ───────────────────────────
INSERT INTO visits (id, org_id, daily_log_id, user_id, project_id, mode, purpose, outcome, km, status, arrived_at, completed_at, approved_by, approved_at)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.log_id::uuid, v.uid::uuid, v.project::uuid,
       'direct', v.purpose, v.outcome, v.km::numeric, v.status::visit_status,
       (CURRENT_DATE - v.doff::int) + time '11:00',
       (CURRENT_DATE - v.doff::int) + time '12:30',
       v.approver::uuid, (CURRENT_DATE - v.doff::int) + time '15:00'
FROM (VALUES
    ('00000000-0000-0000-0000-000000000601', '00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000024', '00000000-0000-0000-0000-000000000110', '0', 'Gearbox price discussion', 'Customer asked for 3% discount', '18.0', 'approved', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000602', '00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000024', '00000000-0000-0000-0000-000000000116', '1', 'Fasteners requirement gathering', 'Shared BOQ for quote', '14.5', 'approved', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000603', '00000000-0000-0000-0000-000000000504', '00000000-0000-0000-0000-000000000025', '00000000-0000-0000-0000-000000000111', '0', 'Compressor demo at site', 'Demo went well', '32.0', 'pending_approval', NULL),
    ('00000000-0000-0000-0000-000000000604', '00000000-0000-0000-0000-000000000505', '00000000-0000-0000-0000-000000000025', '00000000-0000-0000-0000-000000000115', '1', 'Lubricants trial follow-up', 'Trial order likely', '21.0', 'approved', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000605', '00000000-0000-0000-0000-000000000507', '00000000-0000-0000-0000-000000000026', '00000000-0000-0000-0000-000000000118', '0', 'New plant enquiry visit', 'Collected layout drawings', '26.5', 'pending_approval', NULL),
    ('00000000-0000-0000-0000-000000000606', '00000000-0000-0000-0000-000000000508', '00000000-0000-0000-0000-000000000026', '00000000-0000-0000-0000-000000000112', '1', 'Sensors technical meeting', 'Spec frozen', '16.0', 'approved', '00000000-0000-0000-0000-000000000023'),
    ('00000000-0000-0000-0000-000000000607', '00000000-0000-0000-0000-000000000510', '00000000-0000-0000-0000-000000000027', '00000000-0000-0000-0000-000000000113', '0', 'Bearings contract review', 'Commercial terms shared', '19.0', 'approved', '00000000-0000-0000-0000-000000000023'),
    ('00000000-0000-0000-0000-000000000608', '00000000-0000-0000-0000-000000000511', '00000000-0000-0000-0000-000000000027', '00000000-0000-0000-0000-000000000117', '1', 'Belts replacement survey', 'Measured 14 conveyors', '23.0', 'pending_approval', NULL)
) AS v(id, log_id, uid, project, doff, purpose, outcome, km, status, approver)
WHERE NOT EXISTS (SELECT 1 FROM visits x WHERE x.id = v.id::uuid);

-- ── One outstation trip with bills ─────────────────────────────────────────
INSERT INTO travel_trips (id, org_id, user_id, title, destination, start_date, end_date, status, submitted_at, approved_by, approved_at)
SELECT '00000000-0000-0000-0000-000000000701', (SELECT id FROM _seed_root),
       '00000000-0000-0000-0000-000000000026', 'Coimbatore customer meet', 'Coimbatore',
       CURRENT_DATE - 6, CURRENT_DATE - 5, 'approved', CURRENT_DATE - 4,
       '00000000-0000-0000-0000-000000000023', CURRENT_DATE - 4
WHERE NOT EXISTS (SELECT 1 FROM travel_trips t WHERE t.id = '00000000-0000-0000-0000-000000000701');

-- ── Expenses: visit km + trip bills ────────────────────────────────────────
INSERT INTO expenses (id, org_id, visit_id, trip_id, user_id, type, amount, km, rate_snapshot, note, spent_on)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.visit::uuid, v.trip::uuid, v.uid::uuid,
       v.typ::expense_type, v.amount::numeric, v.km::numeric, v.rate::numeric, v.note,
       CURRENT_DATE - v.doff::int
FROM (VALUES
    ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000601', NULL, '00000000-0000-0000-0000-000000000024', 'travel', '63.00',  '18.0', '3.50', 'Bike — L&T gearbox visit', '0'),
    ('00000000-0000-0000-0000-000000000802', '00000000-0000-0000-0000-000000000604', NULL, '00000000-0000-0000-0000-000000000025', 'travel', '168.00', '21.0', '8.00', 'Car — lubricants follow-up', '1'),
    ('00000000-0000-0000-0000-000000000803', '00000000-0000-0000-0000-000000000607', NULL, '00000000-0000-0000-0000-000000000027', 'travel', '152.00', '19.0', '8.00', 'Car — bearings review', '0'),
    ('00000000-0000-0000-0000-000000000811', NULL, '00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-000000000026', 'train', '1450.00', NULL, NULL, 'Chennai–Coimbatore train', '6'),
    ('00000000-0000-0000-0000-000000000812', NULL, '00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-000000000026', 'hotel', '2800.00', NULL, NULL, 'Hotel one night', '5'),
    ('00000000-0000-0000-0000-000000000813', NULL, '00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-000000000026', 'food',  '650.00',  NULL, NULL, 'Meals during travel', '5')
) AS v(id, visit, trip, uid, typ, amount, km, rate, note, doff)
WHERE NOT EXISTS (SELECT 1 FROM expenses e WHERE e.id = v.id::uuid);

-- ── One submitted expense claim with items ─────────────────────────────────
INSERT INTO claims (id, org_id, user_id, period_start, period_end, total_km, total_amount, status)
SELECT '00000000-0000-0000-0000-000000000901', (SELECT id FROM _seed_root),
       '00000000-0000-0000-0000-000000000024', CURRENT_DATE - 7, CURRENT_DATE, 18.0, 63.00, 'submitted'
WHERE NOT EXISTS (SELECT 1 FROM claims c WHERE c.id = '00000000-0000-0000-0000-000000000901');

INSERT INTO claim_items (org_id, claim_id, expense_id)
SELECT (SELECT id FROM _seed_root), '00000000-0000-0000-0000-000000000901', '00000000-0000-0000-0000-000000000801'
WHERE NOT EXISTS (SELECT 1 FROM claim_items ci WHERE ci.claim_id = '00000000-0000-0000-0000-000000000901' AND ci.expense_id = '00000000-0000-0000-0000-000000000801');

-- ── Timesheets for this week ───────────────────────────────────────────────
INSERT INTO timesheets (id, org_id, user_id, project_id, work_date, hours, description, status, approved_by)
SELECT v.id::uuid, (SELECT id FROM _seed_root), v.uid::uuid, v.project::uuid,
       date_trunc('week', CURRENT_DATE)::date + v.doff::int, v.hours::numeric,
       v.descr, 'approved', v.approver::uuid
FROM (VALUES
    ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000024', '00000000-0000-0000-0000-000000000110', '0', '8',  'Gearbox negotiation prep', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000a02', '00000000-0000-0000-0000-000000000024', '00000000-0000-0000-0000-000000000116', '1', '7',  'Fasteners quote drafting', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000a03', '00000000-0000-0000-0000-000000000025', '00000000-0000-0000-0000-000000000111', '0', '8',  'Compressor demo', '00000000-0000-0000-0000-000000000022'),
    ('00000000-0000-0000-0000-000000000a04', '00000000-0000-0000-0000-000000000026', '00000000-0000-0000-0000-000000000118', '0', '8',  'New plant visit & report', '00000000-0000-0000-0000-000000000023'),
    ('00000000-0000-0000-0000-000000000a05', '00000000-0000-0000-0000-000000000027', '00000000-0000-0000-0000-000000000113', '1', '6',  'Bearings contract review', '00000000-0000-0000-0000-000000000023')
) AS v(id, uid, project, doff, hours, descr, approver)
WHERE NOT EXISTS (SELECT 1 FROM timesheets t WHERE t.id = v.id::uuid);

COMMIT;
