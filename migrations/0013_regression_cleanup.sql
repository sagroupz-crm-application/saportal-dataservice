-- 0013: Regression cleanup — persists everything fixed during the Nov-2026
-- full-stack regression so a fresh database gets the same end state.
-- Idempotent: safe to run multiple times.
--
--   1. Demo salesperson password (companion to 0006, which missed this user
--      because it was created via the UI before the client-side SHA-256
--      login convention).
--   2. Demo opportunities seeded before the sales-revamp features have no
--      salesperson / segment / opportunity_number. Assign them round-robin
--      to the marketing users, alternate Distribution / Projects, and
--      generate O-{EMP}-{FY}-SA-{SEG}-{NNNN} numbers (running sequence per
--      salesperson + financial year + segment, continuing any existing max).

BEGIN;

-- 1. Demo salesperson login: admin@gmail.com (employee code 130) -> Demo@123
UPDATE users
SET password_hash = crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))
WHERE email = 'admin@gmail.com';

-- 2a. Assign salesperson (round-robin over active marketing users) and
--     segment (alternate Distribution / Projects) to demo opportunities
--     that have none. Only touches rows still lacking a salesperson, so
--     re-runs and real data are never disturbed.
WITH sps AS (
  SELECT id, row_number() OVER (ORDER BY employee_code) - 1 AS rn
  FROM users WHERE role = 'marketing_user' AND is_active
),
seg_d AS (SELECT id FROM product_master WHERE level = 1 AND name = 'Distribution'),
seg_p AS (SELECT id FROM product_master WHERE level = 1 AND name = 'Projects'),
numbered AS (
  SELECT p.id, row_number() OVER (ORDER BY p.created_at) - 1 AS rn
  FROM projects p
  WHERE p.salesperson_id IS NULL
)
UPDATE projects
SET salesperson_id = (SELECT id FROM sps WHERE sps.rn = numbered.rn % (SELECT count(*) FROM sps)),
    segment_id     = CASE WHEN numbered.rn % 2 = 0
                          THEN (SELECT id FROM seg_d)
                          ELSE (SELECT id FROM seg_p) END
FROM numbered
WHERE projects.id = numbered.id;

-- 2b. Generate opportunity numbers for anything still unnumbered (or left
--     with the placeholder O-000-… from an earlier partial backfill).
UPDATE projects SET opportunity_number = NULL WHERE opportunity_number LIKE 'O-000-%';

WITH existing AS (
  SELECT (string_to_array(opportunity_number, '-'))[2] AS emp,
         (string_to_array(opportunity_number, '-'))[3] AS fy,
         (string_to_array(opportunity_number, '-'))[5] AS seg,
         max(((string_to_array(opportunity_number, '-'))[6])::int) AS max_seq
  FROM projects
  WHERE opportunity_number IS NOT NULL
  GROUP BY 1, 2, 3
),
nulls AS (
  SELECT p.id,
         COALESCE(sp.employee_code, '000') AS emp,
         CASE WHEN extract(month FROM p.created_at) < 4
              THEN lpad(((extract(year FROM p.created_at) - 1)::int % 100)::text, 2, '0')
                || lpad((extract(year FROM p.created_at)::int % 100)::text, 2, '0')
              ELSE lpad((extract(year FROM p.created_at)::int % 100)::text, 2, '0')
                || lpad(((extract(year FROM p.created_at) + 1)::int % 100)::text, 2, '0')
         END AS fy,
         CASE upper(COALESCE(seg.name, 'X'))
              WHEN 'DISTRIBUTION' THEN 'D'
              WHEN 'PROJECTS'    THEN 'P'
              ELSE upper(left(COALESCE(seg.name, 'X'), 1))
         END AS seg,
         row_number() OVER (
           PARTITION BY COALESCE(sp.employee_code, '000'),
                        CASE WHEN extract(month FROM p.created_at) < 4
                             THEN (extract(year FROM p.created_at) - 1)::int
                             ELSE extract(year FROM p.created_at)::int END,
                        upper(COALESCE(seg.name, 'X'))
           ORDER BY p.created_at, p.id
         ) AS rn
  FROM projects p
  LEFT JOIN users sp ON sp.id = p.salesperson_id
  LEFT JOIN product_master seg ON seg.id = p.segment_id
  WHERE p.opportunity_number IS NULL
)
UPDATE projects p
SET opportunity_number = 'O-' || n.emp || '-' || n.fy || '-SA-' || n.seg || '-' ||
       lpad((n.rn + COALESCE(e.max_seq, 0))::text, 4, '0')
FROM nulls n
LEFT JOIN existing e
       ON e.emp = n.emp AND e.fy = n.fy AND e.seg = n.seg
WHERE p.id = n.id;

COMMIT;
