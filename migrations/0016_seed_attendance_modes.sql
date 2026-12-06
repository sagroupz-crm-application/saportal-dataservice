-- 0016_seed_attendance_modes.sql
-- Demo rows so wfh / site_visit / od flows (descriptions, approvals) show data.
-- No-op when the demo seed has not been applied (fresh production DBs).
BEGIN;

-- Anitha: WFH last Monday + this Monday, approved by lead then HR
INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        check_in_at, check_out_at, check_in_type, check_out_type)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000024',
       d, 'wfh'::work_mode, 'approved'::attendance_approval,
       'Working from home — preparing the BCH quotation and joining the 3 pm review call.',
       d + time '09:12', d + time '18:24', 'home', 'home'
FROM generate_series(CURRENT_DATE - 7, CURRENT_DATE - 7, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000024')
ON CONFLICT (user_id, day) DO NOTHING;

INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        check_in_at, check_out_at, check_in_type, check_out_type)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000024',
       d, 'wfh'::work_mode, 'pending_lead'::attendance_approval,
       'WFH today — cable tray layout finalization and vendor follow-ups.',
       d + time '09:05', NULL, 'home', NULL
FROM generate_series(CURRENT_DATE - 10, CURRENT_DATE - 10, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000024')
ON CONFLICT (user_id, day) DO NOTHING;

-- Bala: site visit yesterday (lead approved, waiting HR), OD today pending lead
INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        check_in_at, check_out_at, check_in_type, check_out_type, total_km)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000025',
       d, 'site_visit'::work_mode, 'pending_hr'::attendance_approval,
       'Client site visit — pressure transmitter commissioning support at BCH plant.',
       d + time '09:40', d + time '17:52', 'other', 'other', 42.50
FROM generate_series(CURRENT_DATE - 11, CURRENT_DATE - 11, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000025')
ON CONFLICT (user_id, day) DO NOTHING;

INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        check_in_at, check_out_at, check_in_type, check_out_type)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000025',
       d, 'od'::work_mode, 'pending_lead'::attendance_approval,
       'On duty — distributor meet at Coimbatore branch, product briefing and order follow-up.',
       d + time '08:55', NULL, 'other', NULL
FROM generate_series(CURRENT_DATE - 12, CURRENT_DATE - 12, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000025')
ON CONFLICT (user_id, day) DO NOTHING;

-- Chandru: site visit 13 days ago, fully approved
INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        check_in_at, check_out_at, check_in_type, check_out_type, total_km)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000026',
       d, 'site_visit'::work_mode, 'approved'::attendance_approval,
       'Panel wiring inspection at customer site — snag list closure with service team.',
       d + time '10:02', d + time '18:10', 'other', 'other', 38.20
FROM generate_series(CURRENT_DATE - 13, CURRENT_DATE - 13, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000026')
ON CONFLICT (user_id, day) DO NOTHING;

-- Divya: WFH 3 days ago, rejected with remarks (shows the reject flow)
INSERT INTO daily_logs (org_id, user_id, day, work_mode, approval, work_description,
                        approval_remarks, check_in_at, check_out_at, check_in_type, check_out_type)
SELECT '3f805bd2-cbf6-479f-b4e3-d656bc9d084d', '00000000-0000-0000-0000-000000000027',
       d, 'wfh'::work_mode, 'rejected'::attendance_approval,
       'WFH — documentation and CRM updates.',
       'Client demo scheduled today; please work from the office.',
       d + time '09:20', d + time '17:45', 'home', 'home'
FROM generate_series(CURRENT_DATE - 3, CURRENT_DATE - 3, interval '1 day') d
WHERE EXISTS (SELECT 1 FROM organizations WHERE id = '3f805bd2-cbf6-479f-b4e3-d656bc9d084d')
  AND EXISTS (SELECT 1 FROM users WHERE id = '00000000-0000-0000-0000-000000000027')
ON CONFLICT (user_id, day) DO NOTHING;

COMMIT;
