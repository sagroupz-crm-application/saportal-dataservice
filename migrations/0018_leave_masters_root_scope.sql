-- 0018_leave_masters_root_scope.sql — Leave masters live at the company root
-- org only. 0017 seeded them for every org (customers included), which made
-- balances/types appear once per org. Remove non-root seeds; masters are now
-- resolved through the caller's root org in the leaves service.

BEGIN;

DELETE FROM leave_requests WHERE leave_type_id IN (
    SELECT lt.id FROM leave_types lt
    WHERE lt.org_id NOT IN (SELECT id FROM organizations WHERE parent_id IS NULL));
DELETE FROM leave_types WHERE org_id NOT IN (SELECT id FROM organizations WHERE parent_id IS NULL);
DELETE FROM holidays WHERE org_id NOT IN (SELECT id FROM organizations WHERE parent_id IS NULL);

-- safety: any root org missing the default types gets them now
INSERT INTO leave_types (org_id, name, code, accrual_per_year, carry_forward, max_carry)
SELECT o.id, v.name, v.code, v.acc, v.cf, v.mc
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('Casual Leave',    'CL', 12, false, 0),
    ('Sick Leave',      'SL', 12, false, 0),
    ('Earned Leave',    'EL', 15, true,  10),
    ('Optional Holiday','OH',  3, false, 0)
) AS v(name, code, acc, cf, mc)
ON CONFLICT (org_id, code) DO NOTHING;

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
    ('2026-08-26', 'Janmashtami',       true),
    ('2026-09-14', 'Ganesh Chaturthi',  false),
    ('2026-10-02', 'Gandhi Jayanti',    false),
    ('2026-10-20', 'Dussehra',          false),
    ('2026-11-08', 'Diwali',            false),
    ('2026-11-09', 'Diwali Holiday',    false),
    ('2026-12-25', 'Christmas',         false)
) AS h(day, name, opt)
ON CONFLICT (org_id, day, name) DO NOTHING;

COMMIT;
