-- 0031_client_configurability.sql
-- Client workspaces, dynamic organization hierarchy, executable policy metadata,
-- richer custom fields, workflow state and saved report definitions.
-- Existing organizations remain customer/sales records. A workspace owns its
-- users, configuration and organization tree; it is not a customer itself.

BEGIN;

CREATE TABLE IF NOT EXISTS client_workspaces (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code        text NOT NULL,
    name        text NOT NULL,
    home_org_id uuid REFERENCES organizations(id) ON DELETE SET NULL,
    settings    jsonb NOT NULL DEFAULT '{}'::jsonb,
    status      text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended')),
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS client_workspaces_code_key
    ON client_workspaces (lower(code));

ALTER TABLE organizations ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);
ALTER TABLE organizations ADD COLUMN IF NOT EXISTS is_workspace_root boolean NOT NULL DEFAULT false;
ALTER TABLE users ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);
ALTER TABLE users ADD COLUMN IF NOT EXISTS is_platform_admin boolean NOT NULL DEFAULT false;
ALTER TABLE roles ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);
ALTER TABLE stage_master ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);
ALTER TABLE field_definitions ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);
ALTER TABLE workflow_rules ADD COLUMN IF NOT EXISTS workspace_id uuid REFERENCES client_workspaces(id);

-- Preserve every existing record in one backward-compatible workspace.
INSERT INTO client_workspaces (id, code, name, settings)
VALUES (
    '00000000-0000-0000-0000-000000000101',
    'SA',
    'SA Portal',
    '{"timezone":"Asia/Kolkata","locale":"en-IN","currency":"INR","date_format":"DD/MM/YYYY","features":{"sales":true,"attendance":true,"leaves":true,"claims":true,"timesheets":true,"operations":true}}'::jsonb
) ON CONFLICT (id) DO NOTHING;

UPDATE client_workspaces cw
SET home_org_id = (
    SELECT u.org_id FROM users u
    WHERE u.role = 'super_admin' AND u.is_active
    ORDER BY u.created_at LIMIT 1
)
WHERE cw.id = '00000000-0000-0000-0000-000000000101' AND cw.home_org_id IS NULL;

UPDATE organizations SET workspace_id = '00000000-0000-0000-0000-000000000101' WHERE workspace_id IS NULL;
UPDATE users SET workspace_id = '00000000-0000-0000-0000-000000000101' WHERE workspace_id IS NULL;
UPDATE roles SET workspace_id = '00000000-0000-0000-0000-000000000101' WHERE workspace_id IS NULL;
UPDATE stage_master SET workspace_id = '00000000-0000-0000-0000-000000000101' WHERE workspace_id IS NULL;
UPDATE field_definitions fd SET workspace_id = o.workspace_id FROM organizations o WHERE o.id = fd.org_id AND fd.workspace_id IS NULL;
UPDATE workflow_rules wr SET workspace_id = o.workspace_id FROM organizations o WHERE o.id = wr.org_id AND wr.workspace_id IS NULL;
UPDATE users SET is_platform_admin = true WHERE role = 'super_admin' AND workspace_id = '00000000-0000-0000-0000-000000000101';
UPDATE organizations o SET is_workspace_root = true
FROM client_workspaces cw WHERE cw.home_org_id = o.id;

ALTER TABLE organizations ALTER COLUMN workspace_id SET NOT NULL;
ALTER TABLE users ALTER COLUMN workspace_id SET NOT NULL;
ALTER TABLE roles ALTER COLUMN workspace_id SET NOT NULL;
ALTER TABLE stage_master ALTER COLUMN workspace_id SET NOT NULL;
CREATE INDEX IF NOT EXISTS organizations_workspace_idx ON organizations(workspace_id);
CREATE INDEX IF NOT EXISTS users_workspace_idx ON users(workspace_id);
CREATE INDEX IF NOT EXISTS roles_workspace_idx ON roles(workspace_id);
CREATE INDEX IF NOT EXISTS stage_master_workspace_idx ON stage_master(workspace_id);

-- Identity and master-data uniqueness is per client, not global.
DROP INDEX IF EXISTS users_email_key;
DROP INDEX IF EXISTS users_username_key;
DROP INDEX IF EXISTS users_employee_code_key;
CREATE UNIQUE INDEX IF NOT EXISTS users_workspace_email_key
    ON users (workspace_id, lower(email::text)) WHERE email IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS users_workspace_username_key
    ON users (workspace_id, lower(username::text)) WHERE username IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS users_workspace_employee_code_key
    ON users (workspace_id, lower(employee_code)) WHERE employee_code IS NOT NULL;
ALTER TABLE roles DROP CONSTRAINT IF EXISTS roles_name_key;
ALTER TABLE stage_master DROP CONSTRAINT IF EXISTS stage_master_name_key;
CREATE UNIQUE INDEX IF NOT EXISTS roles_workspace_name_key ON roles(workspace_id, lower(name));
CREATE UNIQUE INDEX IF NOT EXISTS stage_master_workspace_name_key ON stage_master(workspace_id, lower(name));

-- Resolve a client's workspace from any organization without relying on RLS.
CREATE OR REPLACE FUNCTION client_workspace_id(p_org_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET row_security = off AS $$
    SELECT workspace_id FROM organizations WHERE id = p_org_id
$$;
CREATE OR REPLACE FUNCTION current_workspace_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET row_security = off AS $$
    SELECT client_workspace_id(NULLIF(current_setting('app.org_id', true), '')::uuid)
$$;

-- Arbitrary hierarchy: levels describe titles/ranks; units describe the actual
-- reporting tree. Users can belong to multiple units with different levels.
CREATE TABLE IF NOT EXISTS hierarchy_levels (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    name         text NOT NULL,
    code         text NOT NULL,
    rank         int NOT NULL DEFAULT 0,
    is_active    boolean NOT NULL DEFAULT true,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, code),
    UNIQUE (workspace_id, rank)
);
CREATE TABLE IF NOT EXISTS organization_units (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    parent_id    uuid REFERENCES organization_units(id) ON DELETE RESTRICT,
    level_id     uuid REFERENCES hierarchy_levels(id) ON DELETE SET NULL,
    manager_id   uuid REFERENCES users(id) ON DELETE SET NULL,
    name         text NOT NULL,
    code         text NOT NULL,
    settings     jsonb NOT NULL DEFAULT '{}'::jsonb,
    is_active    boolean NOT NULL DEFAULT true,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, code),
    CHECK (parent_id IS NULL OR parent_id <> id)
);
CREATE TABLE IF NOT EXISTS user_unit_memberships (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    unit_id      uuid NOT NULL REFERENCES organization_units(id) ON DELETE CASCADE,
    level_id     uuid REFERENCES hierarchy_levels(id) ON DELETE SET NULL,
    is_primary   boolean NOT NULL DEFAULT true,
    valid_from   date,
    valid_to     date,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, unit_id),
    CHECK (valid_to IS NULL OR valid_from IS NULL OR valid_to >= valid_from)
);
CREATE INDEX IF NOT EXISTS organization_units_workspace_idx ON organization_units(workspace_id, parent_id);
CREATE INDEX IF NOT EXISTS user_unit_memberships_workspace_idx ON user_unit_memberships(workspace_id, user_id);

DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['hierarchy_levels','organization_units','user_unit_memberships'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
        EXECUTE format('DROP POLICY IF EXISTS workspace_isolation ON %I', t);
        EXECUTE format('CREATE POLICY workspace_isolation ON %I USING (workspace_id = current_workspace_id()) WITH CHECK (workspace_id = current_workspace_id())', t);
    END LOOP;
END $$;

INSERT INTO hierarchy_levels (workspace_id, name, code, rank)
SELECT cw.id, v.name, v.code, v.rank
FROM client_workspaces cw
CROSS JOIN (VALUES
    ('Director','director',10),('Manager','manager',20),('Lead','lead',30),('Employee','employee',40)
) AS v(name,code,rank)
ON CONFLICT (workspace_id, code) DO NOTHING;

-- Leave behavior is configured per leave type and enforced by leave service.
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS accrual_mode text NOT NULL DEFAULT 'monthly'
    CHECK (accrual_mode IN ('monthly','annual'));
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS notice_days int NOT NULL DEFAULT 0 CHECK (notice_days >= 0);
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS min_days numeric(6,1) NOT NULL DEFAULT 0 CHECK (min_days >= 0);
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS max_consecutive_days int CHECK (max_consecutive_days IS NULL OR max_consecutive_days > 0);
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS allow_negative boolean NOT NULL DEFAULT false;
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS working_days int[] NOT NULL DEFAULT ARRAY[1,2,3,4,5,6];
ALTER TABLE leave_types ADD COLUMN IF NOT EXISTS session_options jsonb NOT NULL DEFAULT '["full","first_half","second_half"]'::jsonb;
ALTER TABLE leave_requests ADD COLUMN IF NOT EXISTS workflow_step int NOT NULL DEFAULT 0;
ALTER TABLE claims ADD COLUMN IF NOT EXISTS workflow_step int NOT NULL DEFAULT 0;

-- Backward-compatible approver types. Existing role/user rules keep working.
ALTER TABLE workflow_rules ADD COLUMN IF NOT EXISTS approver_type text NOT NULL DEFAULT 'role'
    CHECK (approver_type IN ('role','user','manager','unit_manager'));
ALTER TABLE workflow_rules ADD COLUMN IF NOT EXISTS unit_id uuid REFERENCES organization_units(id) ON DELETE SET NULL;
ALTER TABLE workflow_rules ADD COLUMN IF NOT EXISTS conditions jsonb NOT NULL DEFAULT '{}'::jsonb;
UPDATE workflow_rules SET approver_type = 'user' WHERE approver_user_id IS NOT NULL;
ALTER TABLE workflow_rules DROP CONSTRAINT IF EXISTS workflow_rules_check;
ALTER TABLE workflow_rules DROP CONSTRAINT IF EXISTS workflow_rules_approver_check;
ALTER TABLE workflow_rules ADD CONSTRAINT workflow_rules_approver_check CHECK (
    approver_type IN ('manager','unit_manager') OR approver_role IS NOT NULL OR approver_user_id IS NOT NULL
);

CREATE TABLE IF NOT EXISTS approval_history (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    entity_type  text NOT NULL,
    entity_id    uuid NOT NULL,
    step_order   int NOT NULL,
    step_label   text,
    actor_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    action       text NOT NULL CHECK (action IN ('approved','rejected','submitted','skipped')),
    remarks      text,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS approval_history_entity_idx ON approval_history(entity_type, entity_id, created_at);
ALTER TABLE approval_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE approval_history FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON approval_history
    USING (workspace_id = current_workspace_id()) WITH CHECK (workspace_id = current_workspace_id());

-- One resolver is used by leave and claim runtimes. Amount-conditioned rules
-- are evaluated before this function; this function checks the actual actor.
CREATE OR REPLACE FUNCTION workflow_approver_matches(
    p_org_id uuid, p_request_type text, p_step int, p_actor uuid, p_owner uuid
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET row_security = off AS $$
DECLARE
    r workflow_rules%ROWTYPE;
    actor_role text;
    actor_dynamic_role text;
    manager_ok boolean;
BEGIN
    IF p_actor = p_owner THEN RETURN false; END IF;
    SELECT * INTO r FROM workflow_rules
    WHERE org_id = p_org_id AND request_type = p_request_type
      AND step_order = p_step AND is_active;
    IF NOT FOUND THEN RETURN false; END IF;
    SELECT u.role::text, ro.name INTO actor_role, actor_dynamic_role
    FROM users u LEFT JOIN roles ro ON ro.id = u.role_id
    WHERE u.id = p_actor AND u.is_active;
    IF NOT FOUND THEN RETURN false; END IF;
    CASE r.approver_type
        WHEN 'user' THEN RETURN r.approver_user_id = p_actor;
        WHEN 'role' THEN RETURN r.approver_role = actor_role OR r.approver_role = actor_dynamic_role;
        WHEN 'manager' THEN
            RETURN EXISTS(SELECT 1 FROM users owner WHERE owner.id = p_owner AND owner.manager_id = p_actor);
        WHEN 'unit_manager' THEN
            SELECT EXISTS(
                SELECT 1 FROM user_unit_memberships m
                JOIN organization_units ou ON ou.id = m.unit_id
                WHERE m.user_id = p_owner AND ou.manager_id = p_actor AND ou.is_active
                  AND (r.unit_id IS NULL OR ou.id = r.unit_id)
                  AND (m.valid_from IS NULL OR m.valid_from <= CURRENT_DATE)
                  AND (m.valid_to IS NULL OR m.valid_to >= CURRENT_DATE)
            ) INTO manager_ok;
            RETURN manager_ok;
        ELSE RETURN false;
    END CASE;
END $$;

CREATE TABLE IF NOT EXISTS saved_reports (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    name         text NOT NULL,
    description  text,
    dataset      text NOT NULL,
    config       jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (workspace_id, name)
);
ALTER TABLE saved_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE saved_reports FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON saved_reports
    USING (workspace_id = current_workspace_id()) WITH CHECK (workspace_id = current_workspace_id());

-- Atomic platform-admin onboarding. The function is callable only by an
-- existing platform administrator; client super admins cannot create tenants.
CREATE OR REPLACE FUNCTION create_client_workspace(
    p_actor uuid, p_code text, p_name text, p_admin_name text,
    p_admin_email text, p_password_hash text, p_settings jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET row_security = off AS $$
DECLARE
    v_ws uuid := gen_random_uuid();
    v_org uuid := gen_random_uuid();
    v_user uuid := gen_random_uuid();
    v_role uuid;
    v_default uuid := '00000000-0000-0000-0000-000000000101';
    v_home uuid;
BEGIN
    IF NOT EXISTS(SELECT 1 FROM users WHERE id = p_actor AND is_platform_admin AND is_active) THEN
        RAISE EXCEPTION 'platform administrator required' USING ERRCODE = '42501';
    END IF;
    IF p_code !~ '^[A-Za-z][A-Za-z0-9_-]{1,23}$' THEN
        RAISE EXCEPTION 'workspace code must be 2-24 letters, digits, underscore or hyphen';
    END IF;
    IF NULLIF(trim(p_name),'') IS NULL OR NULLIF(trim(p_admin_name),'') IS NULL
       OR NULLIF(trim(p_admin_email),'') IS NULL OR NULLIF(p_password_hash,'') IS NULL THEN
        RAISE EXCEPTION 'workspace name and administrator details are required';
    END IF;
    SELECT home_org_id INTO v_home FROM client_workspaces WHERE id = v_default;
    INSERT INTO client_workspaces(id,code,name,settings) VALUES(v_ws,upper(p_code),trim(p_name),COALESCE(p_settings,'{}'::jsonb));
    INSERT INTO organizations(id,name,workspace_id,is_workspace_root,settings)
    VALUES(v_org,trim(p_name)||' Workspace',v_ws,true,'{}'::jsonb);
    UPDATE client_workspaces SET home_org_id=v_org WHERE id=v_ws;
    INSERT INTO roles(workspace_id,name,description,base_role,menus,is_system)
    SELECT v_ws,name,description,base_role,menus,is_system FROM roles WHERE workspace_id=v_default;
    INSERT INTO stage_master(workspace_id,name,percentage,sort_order,outcome,is_active)
    SELECT v_ws,name,percentage,sort_order,outcome,is_active FROM stage_master WHERE workspace_id=v_default;
    INSERT INTO hierarchy_levels(workspace_id,name,code,rank)
    SELECT v_ws,name,code,rank FROM hierarchy_levels WHERE workspace_id=v_default;
    INSERT INTO org_settings(org_id,key,value)
    SELECT v_org,key,value FROM org_settings WHERE org_id=v_home
    ON CONFLICT (org_id,key) DO NOTHING;
    INSERT INTO leave_types(org_id,name,code,accrual_per_year,carry_forward,max_carry,
                            accrual_mode,notice_days,min_days,max_consecutive_days,allow_negative,working_days,session_options)
    SELECT v_org,name,code,accrual_per_year,carry_forward,max_carry,
           accrual_mode,notice_days,min_days,max_consecutive_days,allow_negative,working_days,session_options
    FROM leave_types WHERE org_id=v_home ON CONFLICT (org_id,code) DO NOTHING;
    SELECT id INTO v_role FROM roles WHERE workspace_id=v_ws AND base_role='super_admin' LIMIT 1;
    INSERT INTO users(id,workspace_id,org_id,name,first_name,email,password_hash,role,role_id,is_platform_admin)
    VALUES(v_user,v_ws,v_org,trim(p_admin_name),trim(p_admin_name),trim(p_admin_email),p_password_hash,'super_admin',v_role,false);
    RETURN jsonb_build_object('workspace_id',v_ws,'workspace_code',upper(p_code),'org_id',v_org,'admin_user_id',v_user);
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'workspace code or administrator email already exists';
END $$;

COMMIT;
