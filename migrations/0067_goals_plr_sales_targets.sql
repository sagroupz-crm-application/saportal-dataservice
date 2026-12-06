-- Goals & appraisal (head + HR approval, quarterly reviews), PLR generation,
-- and salesperson target setting with admin-controlled monthly split.
BEGIN;

-- ---- Goals ---------------------------------------------------------------
CREATE TABLE IF NOT EXISTS user_goals (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    uuid NOT NULL,
    org_id          uuid NOT NULL,
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    fy_year         text NOT NULL,                -- e.g. '2026-27' (April–March)
    title           text NOT NULL,
    description     text,
    category        text NOT NULL DEFAULT 'performance'
                    CHECK (category IN ('performance','reward','appraisal','development')),
    target_value    numeric(14,2),
    unit            text,                          -- 'amount','count','percent',...
    weightage_pct   numeric(5,2) NOT NULL DEFAULT 0 CHECK (weightage_pct >= 0 AND weightage_pct <= 100),
    status          text NOT NULL DEFAULT 'draft'
                    CHECK (status IN ('draft','pending_head','pending_hr','active','rejected')),
    head_id         uuid REFERENCES users(id) ON DELETE SET NULL,
    head_approved_at timestamptz,
    head_comment    text,
    hr_id           uuid REFERENCES users(id) ON DELETE SET NULL,
    hr_approved_at  timestamptz,
    hr_comment      text,
    created_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    is_active       boolean NOT NULL DEFAULT true,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS user_goals_ws_user_idx ON user_goals (workspace_id, user_id, fy_year);
CREATE INDEX IF NOT EXISTS user_goals_ws_status_idx ON user_goals (workspace_id, status);

-- Quarterly review: one mark + comments per goal per quarter.
CREATE TABLE IF NOT EXISTS goal_reviews (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    goal_id      uuid NOT NULL REFERENCES user_goals(id) ON DELETE CASCADE,
    quarter      smallint NOT NULL CHECK (quarter BETWEEN 1 AND 4),
    marks        numeric(5,2) NOT NULL CHECK (marks BETWEEN 0 AND 100),
    comments     text,
    reviewed_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (goal_id, quarter)
);

-- ---- PLR (performance-linked reward) cycles ------------------------------
CREATE TABLE IF NOT EXISTS plr_cycles (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL,
    fy_year      text NOT NULL,
    name         text NOT NULL,
    status       text NOT NULL DEFAULT 'open' CHECK (status IN ('open','finalized')),
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, fy_year)
);

CREATE TABLE IF NOT EXISTS plr_entries (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cycle_id        uuid NOT NULL REFERENCES plr_cycles(id) ON DELETE CASCADE,
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    review_score    numeric(5,2),              -- avg of quarterly marks across active goals
    goals_count     integer NOT NULL DEFAULT 0,
    plr_percent     numeric(5,2) NOT NULL,     -- reward % of gross applied
    current_gross   numeric(14,2) NOT NULL DEFAULT 0,
    increment_amount numeric(14,2) NOT NULL DEFAULT 0,
    revised_gross   numeric(14,2) NOT NULL DEFAULT 0,
    remarks         text,
    created_at      timestamptz NOT NULL DEFAULT now(),
    UNIQUE (cycle_id, user_id)
);

-- ---- Salesperson targets ---------------------------------------------------
CREATE TABLE IF NOT EXISTS sales_targets (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id  uuid NOT NULL,
    user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    fy_year       text NOT NULL,
    segment_id    uuid REFERENCES product_master(id) ON DELETE SET NULL,
    vertical_id   uuid REFERENCES product_master(id) ON DELETE SET NULL,
    brand_id      uuid REFERENCES product_master(id) ON DELETE SET NULL,
    annual_amount numeric(14,2) NOT NULL CHECK (annual_amount > 0),
    created_by    uuid REFERENCES users(id) ON DELETE SET NULL,
    is_active     boolean NOT NULL DEFAULT true,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sales_targets_ws_user_idx ON sales_targets (workspace_id, user_id, fy_year);

-- Admin-set monthly split of the annual target (percentages must total 100).
CREATE TABLE IF NOT EXISTS sales_target_month_split (
    target_id uuid NOT NULL REFERENCES sales_targets(id) ON DELETE CASCADE,
    month     smallint NOT NULL CHECK (month BETWEEN 1 AND 12),
    pct       numeric(5,2) NOT NULL CHECK (pct >= 0),
    PRIMARY KEY (target_id, month)
);

-- ---- Seed demo data --------------------------------------------------------
-- Goals for the admin + one demo employee, active after head+HR approval.
INSERT INTO user_goals (workspace_id, org_id, user_id, fy_year, title, description, category,
                        target_value, unit, weightage_pct, status, head_approved_at, head_comment,
                        hr_approved_at, hr_comment, created_by)
SELECT w.id, u.org_id, u.id, '2026-27', v.title, v.description, v.category,
       v.target_value, v.unit, v.weightage, 'active', now() - interval '20 days', 'Aligned with team plan.',
       now() - interval '18 days', 'Approved. Track quarterly.', u.id
FROM users u
CROSS JOIN client_workspaces w
CROSS JOIN LATERAL (
    VALUES
        ('Achieve 1.2 Cr new business closures', 'Close new business worth Rs 1.2 crore across mapped verticals by March 2027.', 'performance', 12000000, 'INR', 50.0),
        ('Add 25 qualified enterprise opportunities', 'Create and qualify at least 25 enterprise opportunities in the CRM pipeline.', 'performance', 25, 'count', 30.0),
        ('Maintain 90% visit discipline', 'Complete planned beats and visits with GPS check-ins on at least 90% of working days.', 'appraisal', 90, 'percent', 20.0)
) AS v(title, description, category, target_value, unit, weightage)
WHERE u.email = 'admin@saportal.local'
  AND NOT EXISTS (SELECT 1 FROM user_goals g WHERE g.user_id = u.id AND g.fy_year = '2026-27' AND g.title = v.title);

-- Quarterly reviews with marks + comments on the first two goals.
INSERT INTO goal_reviews (goal_id, quarter, marks, comments, reviewed_by)
SELECT g.id, q.quarter, q.marks, q.comments, g.user_id
FROM user_goals g
CROSS JOIN LATERAL (VALUES
    (1, 78.0, 'Q1: Good start — 28% of closure target done. Push enterprise pipeline in Q2.'),
    (2, 85.0, 'Q1: Strong — 9 opportunities qualified against a pro-rated 6.')
) AS q(quarter, marks, comments)
WHERE g.fy_year = '2026-27'
  AND g.title IN ('Achieve 1.2 Cr new business closures', 'Add 25 qualified enterprise opportunities')
  AND NOT EXISTS (SELECT 1 FROM goal_reviews r WHERE r.goal_id = g.id AND r.quarter = q.quarter);

INSERT INTO goal_reviews (goal_id, quarter, marks, comments, reviewed_by)
SELECT g.id, 2, 82.0, 'Q2: On track — cumulative 55% of closure target. Visit discipline slipped in June.', g.user_id
FROM user_goals g
WHERE g.fy_year = '2026-27' AND g.title = 'Achieve 1.2 Cr new business closures'
  AND NOT EXISTS (SELECT 1 FROM goal_reviews r WHERE r.goal_id = g.id AND r.quarter = 2);

-- Sales target for a demo salesperson (first active marketing_user) on the first
-- level-1 (segment) node, with an admin monthly split totalling 100%.
WITH salesperson AS (
    SELECT u.id, u.org_id FROM users u
    WHERE u.is_active AND u.role::text IN ('marketing_user','manager')
    ORDER BY u.created_at LIMIT 1
), seg AS (
    SELECT p.id FROM product_master p WHERE p.level = 1 AND p.is_active ORDER BY p.sort_order, p.name LIMIT 1
)
INSERT INTO sales_targets (workspace_id, user_id, fy_year, segment_id, annual_amount, created_by)
SELECT w.id, s.id, '2026-27', seg.id, 6000000, (SELECT id FROM users WHERE email='admin@saportal.local')
FROM salesperson s, seg, client_workspaces w
WHERE NOT EXISTS (
    SELECT 1 FROM sales_targets t WHERE t.user_id = s.id AND t.fy_year = '2026-27' AND t.segment_id = seg.id
);

INSERT INTO sales_target_month_split (target_id, month, pct)
SELECT t.id, m.month, m.pct
FROM sales_targets t
CROSS JOIN LATERAL (VALUES
    (1, 6.0), (2, 6.0), (3, 8.0), (4, 8.0), (5, 9.0), (6, 8.0),
    (7, 7.0), (8, 7.0), (9, 9.0), (10, 10.0), (11, 11.0), (12, 11.0)
) AS m(month, pct)
WHERE t.fy_year = '2026-27'
  AND NOT EXISTS (SELECT 1 FROM sales_target_month_split s WHERE s.target_id = t.id);

-- Demo closures so the target dashboard shows achievement immediately.
INSERT INTO projects (org_id, name, status, approval_status, custom_fields, workflow_step,
    target_value, closed_amount, closed_at, salesperson_id, segment_id, created_by)
SELECT u.org_id, v.name, 'completed', 'approved', '{}'::jsonb, 0,
    v.amt, v.amt, v.closed::date, t.user_id, t.segment_id, t.user_id
FROM sales_targets t
JOIN users u ON u.id = t.user_id
CROSS JOIN LATERAL (VALUES
    ('DEMO: Solar park order — GreenCo',   1450000, '2026-04-18'),
    ('DEMO: Industrial automation deal',    2200000, '2026-06-30'),
    ('DEMO: Rooftop solar AMC — MetroMall',  950000, '2026-08-12'),
    ('DEMO: Instrumentation retrofit',       780000, '2026-10-05')
) AS v(name, amt, closed)
WHERE t.fy_year = '2026-27' AND t.is_active
  AND NOT EXISTS (SELECT 1 FROM projects p WHERE p.name = v.name);

-- Navigation grants so every role can open the two new screens.
UPDATE roles SET menus = menus || '["goals","sales-targets"]'::jsonb
WHERE NOT (menus @> '\"goals\"'::jsonb AND menus @> '\"sales-targets\"'::jsonb);

COMMIT;
