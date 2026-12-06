-- seed_payroll_demo.sql — demo salary structures for the whole seeded team
-- plus one approved November leave so payroll's leave-day math is visible.
-- Idempotent; safe to re-run.
BEGIN;

INSERT INTO salary_structures (org_id, user_id, basic, hra, conveyance, medical, special, pf, professional_tax)
SELECT u.org_id, u.id, 20000, 8000, 1600, 1250, 3150, 1800, 200
FROM users u
WHERE u.is_active AND u.email <> 'admin@saportal.local'
ON CONFLICT (user_id, effective_from) DO NOTHING;

INSERT INTO leave_requests (org_id, user_id, leave_type_id, from_day, to_day, session, days, reason, status, lead_by, lead_at, hr_by, hr_at)
SELECT u.org_id, u.id,
       (SELECT lt.id FROM leave_types lt WHERE lt.org_id = u.org_id AND lt.code = 'CL' LIMIT 1),
       '2026-11-16', '2026-11-18', 'full', 3, 'Family function out of station.',
       'approved',
       (SELECT m.id FROM users m WHERE m.email = 'latha@saportal.local'),
       '2026-11-10 10:00+05:30',
       (SELECT h.id FROM users h WHERE h.email = 'admin@saportal.local'),
       '2026-11-10 15:30+05:30'
FROM users u
WHERE u.email = 'divya@saportal.local'
  AND NOT EXISTS (
      SELECT 1 FROM leave_requests x
      WHERE x.user_id = u.id AND x.from_day = '2026-11-16' AND x.to_day = '2026-11-18');

COMMIT;
