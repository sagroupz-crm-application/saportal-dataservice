-- 0070_request_tickets.sql
-- Employee ticket & request system with a configurable, multi-level approval
-- engine and automatic SLA escalation (e.g. no response in 3 hours moves the
-- request to the next approver). All configuration lives in request_types:
-- which form fields to collect, who approves at each level (the requester's
-- manager, a base role, or a specific user) and the SLA hours per level.
BEGIN;

DO $$ BEGIN CREATE TYPE ticket_status AS ENUM ('submitted', 'approved', 'rejected', 'cancelled', 'closed');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Configurable request category ("everything should be configurable").
--   form_schema: [{key,label,type(text|number|date|select),options[],required}]
--   chain:       [{name, sla_hours, manager?, role?, user_id?}] in approval order
CREATE TABLE IF NOT EXISTS request_types (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL,
    org_id      uuid NOT NULL,
    key         text NOT NULL,
    name        text NOT NULL,
    department  text NOT NULL DEFAULT '',
    description text NOT NULL DEFAULT '',
    form_schema jsonb NOT NULL DEFAULT '[]'::jsonb,
    chain       jsonb NOT NULL DEFAULT '[]'::jsonb,
    is_active   boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, key)
);

CREATE TABLE IF NOT EXISTS tickets (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    uuid NOT NULL,
    org_id          uuid NOT NULL,
    request_type_id uuid NOT NULL REFERENCES request_types(id),
    requester_id    uuid NOT NULL REFERENCES users(id),
    subject         text NOT NULL,
    description     text NOT NULL DEFAULT '',
    payload         jsonb NOT NULL DEFAULT '{}'::jsonb,
    status          ticket_status NOT NULL DEFAULT 'submitted',
    current_level   integer NOT NULL DEFAULT 1,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS tickets_requester_idx ON tickets (requester_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS tickets_workspace_idx ON tickets (workspace_id, status, created_at DESC);

-- One row per approval level; escalation appends the next level and marks
-- the previous row 'escalated'.
DO $$ BEGIN CREATE TYPE ticket_approval_status AS ENUM ('pending', 'approved', 'rejected', 'escalated');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS ticket_approvals (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ticket_id    uuid NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
    level        integer NOT NULL,
    step_name    text NOT NULL DEFAULT '',
    approver_id  uuid REFERENCES users(id),
    status       ticket_approval_status NOT NULL DEFAULT 'pending',
    due_at       timestamptz,
    acted_at     timestamptz,
    comment      text NOT NULL DEFAULT '',
    notified_at  timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ticket_approvals_pending_idx
    ON ticket_approvals (status, due_at) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS ticket_approvals_ticket_idx ON ticket_approvals (ticket_id, level);

COMMIT;

-- Seed the four standard request types on every existing workspace. Chains
-- resolve "manager" as the requester's reporting manager and escalate
-- through the SLA hours (default 3h per the company rule).
INSERT INTO request_types (workspace_id, org_id, key, name, department, description, form_schema, chain)
SELECT w.id, COALESCE(w.home_org_id, w.id), v.key, v.name, v.department, v.description, v.form_schema::jsonb, v.chain::jsonb
FROM client_workspaces w
CROSS JOIN (VALUES
    ('travel_ticket', 'Travel ticket booking', 'Administration',
     'Flight, train or bus ticket booking for business travel.',
     '[{"key":"travel_date","label":"Travel date","type":"date","required":true},{"key":"from_city","label":"From city","type":"text","required":true},{"key":"to_city","label":"To city","type":"text","required":true},{"key":"mode","label":"Mode","type":"select","options":["Flight","Train","Bus"],"required":true},{"key":"preferred_time","label":"Preferred time","type":"text","required":false},{"key":"purpose","label":"Purpose of travel","type":"text","required":true}]'::text,
     '[{"name":"Manager approval","sla_hours":3,"manager":true},{"name":"HR / Admin desk","sla_hours":3,"role":"hr_admin"}]'::text),
    ('travel_advance', 'Travel advance', 'Finance',
     'Cash advance against an upcoming business trip.',
     '[{"key":"travel_date","label":"Travel date","type":"date","required":true},{"key":"destination","label":"Destination","type":"text","required":true},{"key":"amount","label":"Advance amount (INR)","type":"number","required":true},{"key":"reason","label":"Reason","type":"text","required":true}]'::text,
     '[{"name":"Manager approval","sla_hours":3,"manager":true},{"name":"Management approval","sla_hours":3,"role":"md"}]'::text),
    ('it_support', 'IT support & equipment', 'IT',
     'Laptop, software, access or other IT support requests.',
     '[{"key":"category","label":"Category","type":"select","options":["Hardware","Software","Access / account","Network","Other"],"required":true},{"key":"asset_code","label":"Asset code (if any)","type":"text","required":false},{"key":"needed_by","label":"Needed by","type":"date","required":false},{"key":"details","label":"What do you need?","type":"text","required":true}]'::text,
     '[{"name":"Manager approval","sla_hours":3,"manager":true},{"name":"HR / IT desk","sla_hours":3,"role":"hr_admin"}]'::text),
    ('visiting_card', 'Visiting cards', 'Administration',
     'Print or reprint business visiting cards.',
     '[{"key":"quantity","label":"Quantity","type":"number","required":true},{"key":"title","label":"Designation to print","type":"text","required":false}]'::text,
     '[{"name":"Manager approval","sla_hours":3,"manager":true},{"name":"HR / Admin desk","sla_hours":3,"role":"hr_admin"}]'::text)
) AS v(key, name, department, description, form_schema, chain)
WHERE NOT EXISTS (
    SELECT 1 FROM request_types rt WHERE rt.workspace_id = w.id AND rt.key = v.key
);

-- Requests page is visible to every role that can see the dashboard.
UPDATE roles SET menus = menus || '"requests"'::jsonb
WHERE NOT menus @> '"requests"'::jsonb
  AND menus @> '"dashboard"'::jsonb;
