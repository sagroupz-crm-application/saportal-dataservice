-- 0017_leaves.sql — Leave management & attendance regularization.
-- leave_types / holidays masters, leave_requests and regularizations with the
-- same two-tier (lead → hr) approval flow as attendance. Balances are computed
-- dynamically (accrual_per_year pro-rated by month minus approved days), so no
-- scheduled jobs or materialized balances are needed.

BEGIN;

CREATE TYPE leave_status AS ENUM ('pending_lead', 'pending_hr', 'approved', 'rejected', 'cancelled');
CREATE TYPE leave_session AS ENUM ('full', 'first_half', 'second_half');

-- ---- masters ---------------------------------------------------------------
CREATE TABLE leave_types (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id           uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    name             text NOT NULL,
    code             text NOT NULL,
    accrual_per_year numeric(6,2) NOT NULL DEFAULT 0,
    carry_forward    boolean NOT NULL DEFAULT false,
    max_carry        numeric(6,2) NOT NULL DEFAULT 0,
    is_active        boolean NOT NULL DEFAULT true,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, code)
);

CREATE TABLE holidays (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    day         date NOT NULL,
    name        text NOT NULL,
    is_optional boolean NOT NULL DEFAULT false,
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, day, name)
);

-- ---- transactions ----------------------------------------------------------
CREATE TABLE leave_requests (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    leave_type_id uuid NOT NULL REFERENCES leave_types(id),
    from_day      date NOT NULL,
    to_day        date NOT NULL,
    session       leave_session NOT NULL DEFAULT 'full',
    days          numeric(4,1) NOT NULL DEFAULT 1,
    reason        text,
    status        leave_status NOT NULL DEFAULT 'pending_lead',
    lead_by       uuid REFERENCES users(id) ON DELETE SET NULL,
    lead_at       timestamptz,
    hr_by         uuid REFERENCES users(id) ON DELETE SET NULL,
    hr_at         timestamptz,
    remarks       text,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CHECK (to_day >= from_day)
);
CREATE INDEX leave_requests_org_status ON leave_requests(org_id, status);
CREATE INDEX leave_requests_user_from ON leave_requests(user_id, from_day);

-- Missed check-in/out or wrong-mode days are fixed via a regularization
-- request instead of editing attendance directly.
CREATE TABLE regularizations (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day          date NOT NULL,
    check_in_at  timestamptz,
    check_out_at timestamptz,
    work_mode    work_mode NOT NULL DEFAULT 'office',
    reason       text NOT NULL,
    status       leave_status NOT NULL DEFAULT 'pending_lead',
    lead_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    lead_at      timestamptz,
    hr_by        uuid REFERENCES users(id) ON DELETE SET NULL,
    hr_at        timestamptz,
    remarks      text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, day)
);

-- ---- row-level security ----------------------------------------------------
ALTER TABLE leave_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE leave_types FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON leave_types
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

ALTER TABLE holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE holidays FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON holidays
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

ALTER TABLE leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE leave_requests FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON leave_requests
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

ALTER TABLE regularizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE regularizations FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON regularizations
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

-- ---- seed masters ----------------------------------------------------------
INSERT INTO leave_types (org_id, name, code, accrual_per_year, carry_forward, max_carry)
SELECT o.id, v.name, v.code, v.acc, v.cf, v.mc
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('Casual Leave',    'CL', 12, false, 0),
    ('Sick Leave',      'SL', 12, false, 0),
    ('Earned Leave',    'EL', 15, true,  10),
    ('Optional Holiday','OH',  3, false, 0)
) AS v(name, code, acc, cf, mc);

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
) AS h(day, name, opt);

COMMIT;
