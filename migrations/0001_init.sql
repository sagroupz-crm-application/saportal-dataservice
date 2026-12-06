-- SA Portal v2 schema — single company, organization hierarchy with RLS.
-- organizations form a tree (parent_id); every business table carries org_id.
-- Access rule: a user sees rows in their own organization's subtree.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;  -- gen_random_uuid(), crypt()
CREATE EXTENSION IF NOT EXISTS citext;    -- case-insensitive email

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
CREATE TYPE user_role AS ENUM ('super_admin', 'hr_admin', 'manager', 'lead', 'marketing_user');
CREATE TYPE vehicle_type AS ENUM ('two_wheeler', 'car');
CREATE TYPE visit_mode AS ENUM ('direct', 'in_house', 'call', 'mail');
CREATE TYPE visit_status AS ENUM ('planned', 'in_transit', 'arrived', 'completed', 'pending_approval', 'approved', 'rejected');
CREATE TYPE project_status AS ENUM ('active', 'on_hold', 'completed');
CREATE TYPE stage_status AS ENUM ('pending', 'in_progress', 'completed');
CREATE TYPE expense_type AS ENUM ('travel', 'toll', 'parking', 'meal', 'flight', 'train', 'bus', 'hotel', 'food', 'other');
CREATE TYPE claim_status AS ENUM ('draft', 'submitted', 'tier1_approved', 'tier2_approved', 'rejected');
CREATE TYPE trip_status AS ENUM ('draft', 'submitted', 'approved', 'rejected');
CREATE TYPE check_point_type AS ENUM ('home', 'office', 'other');
CREATE TYPE work_mode AS ENUM ('office', 'wfh', 'site_visit');
CREATE TYPE attendance_approval AS ENUM ('none', 'pending_lead', 'pending_hr', 'approved', 'rejected');
CREATE TYPE doc_type AS ENUM ('quotation', 'contract', 'other');
CREATE TYPE notification_kind AS ENUM ('visit_decision', 'claim_status', 'follow_up', 'mention', 'reminder');
CREATE TYPE entry_status AS ENUM ('draft', 'submitted', 'approved', 'rejected');

-- ---------------------------------------------------------------------------
-- Organization master (tree via parent_id; NULL = root organization)
-- ---------------------------------------------------------------------------
CREATE TABLE organizations (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL,
    parent_id   uuid REFERENCES organizations(id) ON DELETE SET NULL,
    logo_url    text,
    settings    jsonb NOT NULL DEFAULT '{}'::jsonb,  -- {km_cap_daily, ...}
    status      text NOT NULL DEFAULT 'active',      -- active | inactive
    created_at  timestamptz NOT NULL DEFAULT now(),
    CHECK (parent_id IS NULL OR parent_id <> id)
);
-- names unique among siblings (and among roots)
CREATE UNIQUE INDEX organizations_root_name_key
    ON organizations (lower(name)) WHERE parent_id IS NULL;
CREATE UNIQUE INDEX organizations_sibling_name_key
    ON organizations (parent_id, lower(name)) WHERE parent_id IS NOT NULL;

-- org_in_subtree(row_org, base_org): true when row_org is base_org itself or
-- one of its descendants at any depth. Used by RLS policies and reports.
CREATE OR REPLACE FUNCTION org_in_subtree(row_org uuid, base_org uuid)
RETURNS boolean
LANGUAGE sql STABLE
AS $$
    SELECT row_org = base_org OR EXISTS (
        WITH RECURSIVE sub AS (
            SELECT id FROM organizations WHERE id = base_org
            UNION ALL
            SELECT o.id FROM organizations o
            JOIN sub s ON o.parent_id = s.id
        )
        SELECT 1 FROM sub WHERE id = row_org
    );
$$;

-- ---------------------------------------------------------------------------
-- Core tables (every organization-scoped table carries org_id)
-- ---------------------------------------------------------------------------
CREATE TABLE users (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL,  -- maps to organizations(id); no FK by design
    name          text NOT NULL,
    email         citext,
    phone         text,
    role          user_role NOT NULL,
    manager_id    uuid REFERENCES users(id) ON DELETE SET NULL,
    vehicle       vehicle_type,
    home_lat      double precision,
    home_lng      double precision,
    password_hash text NOT NULL,
    is_active     boolean NOT NULL DEFAULT true,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_org_email_key ON users (org_id, lower(email::text));
CREATE INDEX users_org ON users (org_id);

CREATE TABLE expense_rates (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    vehicle       vehicle_type NOT NULL,
    rate_per_km   numeric(10,2) NOT NULL CHECK (rate_per_km >= 0),
    km_cap_daily  numeric(8,2) NOT NULL DEFAULT 200,
    effective_from date NOT NULL DEFAULT CURRENT_DATE,
    UNIQUE (org_id, vehicle, effective_from)
);

CREATE TABLE clients (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    name           text NOT NULL,
    contact_person text,
    phone          text,
    email          text,
    address        text,
    lat            double precision,
    lng            double precision,
    industry       text,
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE projects (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    client_id    uuid NOT NULL REFERENCES clients(id),
    name         text NOT NULL,
    description  text,
    target_value numeric(14,2),
    start_date   date,
    end_date     date,
    status       project_status NOT NULL DEFAULT 'active',
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE project_members (  -- assigned leads & marketing users
    project_id uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    role       user_role NOT NULL,  -- lead | marketing_user
    PRIMARY KEY (project_id, user_id)
);

CREATE TABLE project_stages (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id     uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    name           text NOT NULL,
    sequence       smallint NOT NULL,
    completion_pct numeric(5,2) NOT NULL CHECK (completion_pct BETWEEN 0 AND 100),
    status         stage_status NOT NULL DEFAULT 'pending',
    completed_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    completed_at   timestamptz,
    UNIQUE (project_id, sequence)
);

CREATE TABLE stage_documents (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    stage_id    uuid NOT NULL REFERENCES project_stages(id) ON DELETE CASCADE,
    filename    text NOT NULL,
    doc_type    doc_type NOT NULL DEFAULT 'other',
    blob_key    text NOT NULL,          -- object key in S3/MinIO
    size_bytes  bigint,
    uploaded_by uuid REFERENCES users(id) ON DELETE SET NULL,
    uploaded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE daily_logs (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day          date NOT NULL,
    work_mode    work_mode NOT NULL DEFAULT 'office',
    approval     attendance_approval NOT NULL DEFAULT 'none',  -- wfh/site_visit: lead → hr
    lead_by      uuid REFERENCES users(id) ON DELETE SET NULL,
    lead_at      timestamptz,
    hr_by        uuid REFERENCES users(id) ON DELETE SET NULL,
    hr_at        timestamptz,
    approval_remarks text,
    check_in_distance_m real,      -- metres from office geofence centre at check-in
    check_in_at  timestamptz,
    check_in_lat double precision,
    check_in_lng double precision,
    check_in_type check_point_type,
    check_out_at timestamptz,
    check_out_lat double precision,
    check_out_lng double precision,
    check_out_type check_point_type,
    total_km     numeric(8,2) NOT NULL DEFAULT 0,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, day)
);
CREATE INDEX daily_logs_org_approval ON daily_logs (org_id, approval);

CREATE TABLE visits (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id          uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    daily_log_id    uuid NOT NULL REFERENCES daily_logs(id),
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    project_id      uuid REFERENCES projects(id) ON DELETE SET NULL,
    client_id       uuid REFERENCES clients(id) ON DELETE SET NULL,
    mode            visit_mode NOT NULL,
    purpose         text,
    outcome         text,
    drawbacks       text,
    remarks         text,
    next_plan       text,
    next_plan_date  date,
    km              numeric(8,2) NOT NULL DEFAULT 0,
    km_flagged      boolean NOT NULL DEFAULT false,  -- anomaly: claimed >> GPS trail
    status          visit_status NOT NULL DEFAULT 'planned',
    arrived_at      timestamptz,
    completed_at    timestamptz,
    approved_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    approved_at     timestamptz,
    approval_remarks text,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX visits_org_user_day ON visits (org_id, user_id, created_at);
CREATE INDEX visits_org_status ON visits (org_id, status);

CREATE TABLE visit_comments (  -- append-only, @mentions trigger email/push
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    visit_id     uuid NOT NULL REFERENCES visits(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body         text NOT NULL,
    mentioned    uuid[] NOT NULL DEFAULT '{}',  -- mentioned user ids
    created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE visit_gps_pings (
    id         bigserial PRIMARY KEY,
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    visit_id   uuid NOT NULL REFERENCES visits(id) ON DELETE CASCADE,
    lat        double precision NOT NULL,
    lng        double precision NOT NULL,
    accuracy_m real,
    pinged_at  timestamptz NOT NULL
);
CREATE INDEX gps_pings_visit ON visit_gps_pings (visit_id, pinged_at);

CREATE TABLE travel_trips (  -- outstation travel: bills submitted for approval
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title        text NOT NULL,
    destination  text,
    start_date   date NOT NULL,
    end_date     date NOT NULL,
    status       trip_status NOT NULL DEFAULT 'draft',
    submitted_at timestamptz,
    approved_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    approved_at  timestamptz,
    approval_remarks text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CHECK (end_date >= start_date)
);
CREATE INDEX trips_org_user ON travel_trips (org_id, user_id, created_at);

CREATE TABLE expenses (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    visit_id      uuid REFERENCES visits(id) ON DELETE CASCADE,   -- local field expense
    trip_id       uuid REFERENCES travel_trips(id) ON DELETE CASCADE, -- outstation bill
    user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type          expense_type NOT NULL,
    amount        numeric(10,2) NOT NULL CHECK (amount >= 0),
    km            numeric(8,2),            -- for travel entries
    rate_snapshot numeric(10,2),           -- per-km rate used
    receipt_key   text,                    -- blob object key (bill upload)
    note          text,
    spent_on      date NOT NULL DEFAULT CURRENT_DATE,
    created_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT expenses_link_check CHECK (visit_id IS NOT NULL OR trip_id IS NOT NULL)
);

CREATE TABLE claims (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    period_start date NOT NULL,
    period_end   date NOT NULL,
    total_km     numeric(10,2) NOT NULL DEFAULT 0,
    total_amount numeric(12,2) NOT NULL DEFAULT 0,
    status       claim_status NOT NULL DEFAULT 'draft',
    tier1_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    tier1_at     timestamptz,
    tier1_remarks text,
    tier2_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    tier2_at     timestamptz,
    tier2_remarks text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE claim_items (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    claim_id   uuid NOT NULL REFERENCES claims(id) ON DELETE CASCADE,
    expense_id uuid NOT NULL REFERENCES expenses(id) ON DELETE CASCADE,
    decision   text NOT NULL DEFAULT 'pending',  -- pending | approved | rejected
    remarks    text,
    UNIQUE (claim_id, expense_id)
);

CREATE TABLE targets (  -- sales targets per user per period
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title         text,
    period_start  date NOT NULL,
    period_end    date NOT NULL,
    target_amount numeric(14,2) NOT NULL CHECK (target_amount >= 0),
    created_by    uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CHECK (period_end >= period_start)
);
CREATE INDEX targets_org_user ON targets (org_id, user_id, period_start);

CREATE TABLE closures (  -- won deals counted against targets
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_id  uuid REFERENCES targets(id) ON DELETE SET NULL,
    client_id  uuid REFERENCES clients(id) ON DELETE SET NULL,
    project_id uuid REFERENCES projects(id) ON DELETE SET NULL,
    title      text NOT NULL,
    value      numeric(14,2) NOT NULL CHECK (value >= 0),
    closed_on  date NOT NULL DEFAULT CURRENT_DATE,
    remarks    text,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX closures_org_user ON closures (org_id, user_id, closed_on);

CREATE TABLE timesheets (  -- hours per project per day, weekly approval
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    project_id  uuid NOT NULL REFERENCES projects(id),
    work_date   date NOT NULL,
    hours       numeric(4,2) NOT NULL CHECK (hours > 0 AND hours <= 24),
    description text,
    status      entry_status NOT NULL DEFAULT 'draft',
    approved_by uuid REFERENCES users(id) ON DELETE SET NULL,
    approved_at timestamptz,
    remarks     text,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, project_id, work_date)
);
CREATE INDEX timesheets_org_user ON timesheets (org_id, user_id, work_date);

CREATE TABLE notifications (
    id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id    uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id   uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind      notification_kind NOT NULL,
    title     text NOT NULL,
    body      text,
    link      text,           -- deep link to the record
    read_at   timestamptz,
    emailed_at timestamptz,   -- set once the mention email is dispatched
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user_unread ON notifications (user_id) WHERE read_at IS NULL;

CREATE TABLE audit_logs (
    id        bigserial PRIMARY KEY,
    org_id    uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    entity    text NOT NULL,
    entity_id uuid NOT NULL,
    action    text NOT NULL,
    actor_id  uuid,
    old_val   jsonb,
    new_val   jsonb,
    at        timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- Row-level security: services set app.org_id per transaction.
-- A session sees rows belonging to its organization's subtree.
-- ---------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'users','expense_rates','clients','projects','project_members',
        'project_stages','stage_documents','daily_logs','visits',
        'visit_comments','visit_gps_pings','travel_trips','expenses','claims',
        'claim_items','targets','closures','timesheets','notifications','audit_logs']
    LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY;', t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY;', t);
        EXECUTE format(
            'CREATE POLICY org_isolation ON %I USING (org_in_subtree(org_id, current_setting(''app.org_id'', true)::uuid));', t);
    END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- Seed: root organization + super admin (password: ChangeMe123!)
-- Hashes store bcrypt(sha256(password)) — the form the web UI sends at login.
-- ---------------------------------------------------------------------------
INSERT INTO organizations (id, name, parent_id) VALUES
    ('00000000-0000-0000-0000-000000000001', 'SA Group', NULL);

INSERT INTO users (org_id, name, email, role, password_hash) VALUES
    ('00000000-0000-0000-0000-000000000001', 'Super Admin', 'admin@saportal.local',
     'super_admin', crypt(encode(digest('ChangeMe123!', 'sha256'), 'hex'), gen_salt('bf')));

INSERT INTO expense_rates (org_id, vehicle, rate_per_km, km_cap_daily) VALUES
    ('00000000-0000-0000-0000-000000000001', 'two_wheeler', 3.50, 200),
    ('00000000-0000-0000-0000-000000000001', 'car',         8.00, 200);

COMMIT;
