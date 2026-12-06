-- 0020_payroll.sql — Payroll v1: per-employee salary structures and monthly
-- payslips computed from attendance (LOP) and approved leave. Masters and
-- payslips are org-scoped; holidays for working-day counting come from the
-- company root org (shared with the leaves service).

BEGIN;

CREATE TYPE payslip_status AS ENUM ('draft', 'finalized');

CREATE TABLE salary_structures (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id        uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    basic          numeric(12,2) NOT NULL DEFAULT 0,
    hra            numeric(12,2) NOT NULL DEFAULT 0,
    conveyance     numeric(12,2) NOT NULL DEFAULT 0,
    medical        numeric(12,2) NOT NULL DEFAULT 0,
    special        numeric(12,2) NOT NULL DEFAULT 0,
    pf             numeric(12,2) NOT NULL DEFAULT 0,
    professional_tax numeric(12,2) NOT NULL DEFAULT 0,
    effective_from date NOT NULL DEFAULT CURRENT_DATE,
    is_active      boolean NOT NULL DEFAULT true,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, effective_from)
);
CREATE INDEX salary_structures_org_idx ON salary_structures(org_id, user_id);

CREATE TABLE payslips (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id           uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id          uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    month            date NOT NULL,               -- first day of the month
    working_days     int NOT NULL DEFAULT 0,
    present_days     numeric(5,1) NOT NULL DEFAULT 0,
    leave_days       numeric(5,1) NOT NULL DEFAULT 0,
    lop_days         numeric(5,1) NOT NULL DEFAULT 0,
    gross            numeric(12,2) NOT NULL DEFAULT 0,
    lop_amount       numeric(12,2) NOT NULL DEFAULT 0,
    total_deductions numeric(12,2) NOT NULL DEFAULT 0,
    net_pay          numeric(12,2) NOT NULL DEFAULT 0,
    status           payslip_status NOT NULL DEFAULT 'draft',
    generated_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    generated_at     timestamptz NOT NULL DEFAULT now(),
    finalized_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    finalized_at     timestamptz,
    updated_at       timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, month)
);
CREATE INDEX payslips_org_month ON payslips(org_id, month);

ALTER TABLE salary_structures ENABLE ROW LEVEL SECURITY;
ALTER TABLE salary_structures FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON salary_structures
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

ALTER TABLE payslips ENABLE ROW LEVEL SECURITY;
ALTER TABLE payslips FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON payslips
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

-- Demo structures for the seeded team so payroll can be tried immediately.
INSERT INTO salary_structures (org_id, user_id, basic, hra, conveyance, medical, special, pf, professional_tax)
SELECT u.org_id, u.id, 20000, 8000, 1600, 1250, 3150, 1800, 200
FROM users u
WHERE u.is_active AND u.email <> 'admin@saportal.local'
ON CONFLICT (user_id, effective_from) DO NOTHING;

COMMIT;
