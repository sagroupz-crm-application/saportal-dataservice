-- seed_masters_demo.sql — idempotent re-seed of masters wiped by 0024 reset:
-- claim policies, leave types, holidays and demo clients. Safe to re-run.
BEGIN;

-- Claim policies (defaults per CRM rules; hotel is a hard block).
INSERT INTO claim_policies (org_id, expense_type, period, limit_amount, hard_block)
SELECT o.id, v.t::expense_type, v.p::policy_period, v.lim, v.hard
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('meal',   'daily',    500,  false),
    ('food',   'daily',    750,  false),
    ('hotel',  'daily',   3000,  true),
    ('flight', 'monthly', 15000, false),
    ('train',  'monthly',  5000, false),
    ('bus',    'monthly',  2000, false),
    ('parking','monthly', 1000, false),
    ('toll',   'monthly', 2000, false)
) AS v(t, p, lim, hard)
WHERE NOT EXISTS (
    SELECT 1 FROM claim_policies cp
    WHERE cp.org_id = o.id AND cp.expense_type = v.t::expense_type AND cp.period = v.p::policy_period
);

-- Leave types.
INSERT INTO leave_types (org_id, name, code, accrual_per_year, carry_forward, max_carry)
SELECT o.id, v.name, v.code, v.acc, v.cf, v.mc
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('Casual Leave',    'CL', 12, false, 0),
    ('Sick Leave',      'SL', 12, false, 0),
    ('Earned Leave',    'EL', 15, true,  10),
    ('Optional Holiday','OH',  3, false, 0)
) AS v(name, code, acc, cf, mc)
WHERE NOT EXISTS (SELECT 1 FROM leave_types lt WHERE lt.org_id = o.id AND lt.code = v.code);

-- Holidays 2026.
INSERT INTO holidays (org_id, day, name, is_optional)
SELECT o.id, h.day::date, h.name, h.opt
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('2026-01-01', 'New Year',          false),
    ('2026-01-14', 'Pongal',            false),
    ('2026-01-26', 'Republic Day',      false),
    ('2026-03-04', 'Holi',              false),
    ('2026-03-21', 'Eid al-Fitr',       false),
    ('2026-05-27', 'Bakrid',            false),
    ('2026-08-15', 'Independence Day',  false),
    ('2026-09-14', 'Onam',              true),
    ('2026-10-02', 'Gandhi Jayanti',    false),
    ('2026-10-20', 'Deepavali',         false),
    ('2026-12-25', 'Christmas',         false)
) AS h(day, name, opt)
WHERE NOT EXISTS (SELECT 1 FROM holidays x WHERE x.org_id = o.id AND x.day = h.day::date);

-- Demo clients for beat-plan / visit flows.
INSERT INTO clients (org_id, name, address, lat, lng)
SELECT o.id, v.name, v.addr, v.lat, v.lng
FROM (SELECT id FROM organizations WHERE parent_id IS NULL ORDER BY created_at LIMIT 1) o
CROSS JOIN (VALUES
    ('SP Engineering Works', 'Guindy Industrial Estate, Chennai', 13.0068, 80.2206),
    ('Kaveri Process Plants', 'Ambattur Industrial Estate, Chennai', 13.1143, 80.1481)
) AS v(name, addr, lat, lng)
WHERE NOT EXISTS (SELECT 1 FROM clients c WHERE c.org_id = o.id AND c.name = v.name);

COMMIT;
