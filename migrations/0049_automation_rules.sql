-- Administration Part D: durable, event-based automation rules.
-- Rollback: restore the previous identity build; drop the three native event
-- triggers and their functions; drop automation_due_runs(),
-- enqueue_automation_event(), automation_rule and automation_run_log; then
-- remove automations permission/menu grants. Do not roll back if run history
-- must be retained.
BEGIN;

CREATE TABLE automation_rule (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    name text NOT NULL,
    trigger_event text NOT NULL,
    conditions jsonb NOT NULL DEFAULT '{}'::jsonb,
    actions jsonb NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    max_attempts integer NOT NULL DEFAULT 5 CHECK (max_attempts BETWEEN 1 AND 10),
    created_by uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(org_id,name),
    CHECK (jsonb_typeof(conditions)='object'),
    CHECK (jsonb_typeof(actions)='array')
);
CREATE INDEX automation_rule_trigger ON automation_rule(workspace_id,trigger_event) WHERE is_active;
ALTER TABLE automation_rule ENABLE ROW LEVEL SECURITY;
ALTER TABLE automation_rule FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON automation_rule
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE automation_run_log (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    rule_id uuid NOT NULL REFERENCES automation_rule(id) ON DELETE CASCADE,
    event_id uuid NOT NULL,
    event_name text NOT NULL,
    subject text NOT NULL,
    record_id uuid NOT NULL,
    requester_id uuid REFERENCES users(id) ON DELETE SET NULL,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    status text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','running','succeeded','retrying','failed','skipped')),
    attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count>=0),
    max_attempts integer NOT NULL CHECK (max_attempts BETWEEN 1 AND 10),
    next_run_at timestamptz NOT NULL DEFAULT now(),
    last_run_at timestamptz,
    completed_at timestamptz,
    last_error text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(rule_id,event_id),
    CHECK (jsonb_typeof(payload)='object')
);
CREATE INDEX automation_run_queue ON automation_run_log(next_run_at,created_at)
    WHERE status IN ('queued','retrying');
CREATE INDEX automation_run_rule_history ON automation_run_log(rule_id,created_at DESC);
ALTER TABLE automation_run_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE automation_run_log FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON automation_run_log
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

-- Enqueueing is transactional with the native record transition. Only matching
-- active rules receive a run; UNIQUE(rule_id,event_id) makes delivery idempotent.
CREATE FUNCTION enqueue_automation_event(
    p_org_id uuid,p_event_name text,p_subject text,p_record_id uuid,
    p_requester_id uuid,p_payload jsonb,p_event_id uuid DEFAULT gen_random_uuid()
) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE v_count integer;
BEGIN
    IF p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN
        RAISE EXCEPTION 'automation event payload must be a JSON object';
    END IF;
    INSERT INTO automation_run_log(
        workspace_id,org_id,rule_id,event_id,event_name,subject,record_id,
        requester_id,payload,max_attempts
    )
    SELECT r.workspace_id,r.org_id,r.id,p_event_id,p_event_name,p_subject,p_record_id,
           p_requester_id,p_payload,r.max_attempts
    FROM automation_rule r
    WHERE r.workspace_id=client_workspace_id(p_org_id) AND r.org_id=p_org_id
      AND r.trigger_event=p_event_name AND r.is_active
    ON CONFLICT (rule_id,event_id) DO NOTHING;
    GET DIAGNOSTICS v_count=ROW_COUNT;
    RETURN v_count;
END $$;

CREATE FUNCTION automation_claim_submitted() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM enqueue_automation_event(NEW.org_id,'claim.submitted','expense_claim',NEW.id,NEW.user_id,to_jsonb(NEW));
    RETURN NEW;
END $$;
CREATE TRIGGER automation_claim_submitted
AFTER UPDATE OF status ON claims FOR EACH ROW
WHEN (NEW.status='submitted' AND OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION automation_claim_submitted();

CREATE FUNCTION automation_leave_approved() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM enqueue_automation_event(NEW.org_id,'leave.approved','leave_request',NEW.id,NEW.user_id,to_jsonb(NEW));
    RETURN NEW;
END $$;
CREATE TRIGGER automation_leave_approved
AFTER UPDATE OF status ON leave_requests FOR EACH ROW
WHEN (NEW.status='approved' AND OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION automation_leave_approved();

CREATE FUNCTION automation_opportunity_won() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_requester uuid; v_payload jsonb;
BEGIN
    IF EXISTS(SELECT 1 FROM stage_master sm WHERE sm.id=NEW.stage_id AND sm.outcome='won') THEN
        v_requester:=COALESCE(NEW.salesperson_id,NEW.created_by);
        v_payload:=to_jsonb(NEW)||jsonb_build_object('stage_outcome','won');
        PERFORM enqueue_automation_event(NEW.org_id,'opportunity.won','opportunity',NEW.id,v_requester,v_payload);
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER automation_opportunity_won
AFTER UPDATE OF stage_id ON projects FOR EACH ROW
WHEN (NEW.stage_id IS DISTINCT FROM OLD.stage_id)
EXECUTE FUNCTION automation_opportunity_won();

-- Discovery is definer-only; each run is subsequently locked, scope-checked and
-- executed inside OrgTx so multiple identity replicas cannot execute it twice.
CREATE FUNCTION automation_due_runs() RETURNS TABLE(id uuid,org_id uuid)
LANGUAGE sql SECURITY DEFINER SET row_security=off AS $$
  SELECT id,org_id FROM automation_run_log
  WHERE status IN ('queued','retrying') AND next_run_at<=now()
  ORDER BY next_run_at,created_at LIMIT 100;
$$;
REVOKE ALL ON FUNCTION automation_due_runs() FROM PUBLIC;

-- Automation administration uses the same dynamic permission model as workflows.
CREATE OR REPLACE FUNCTION default_role_permission_allowed(p_base user_role,p_module text,p_action text)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF p_base = 'super_admin' THEN RETURN true; END IF;
    IF p_module = 'audit_logs' THEN
        RETURN p_action = 'view' AND p_base IN ('hr_admin','md','manager');
    END IF;
    IF p_action = 'view' THEN RETURN true; END IF;
    IF p_base = 'md' THEN RETURN p_module = 'settings' AND p_action = 'edit'; END IF;
    IF p_base <> 'hr_admin' THEN RETURN false; END IF;
    CASE p_module
        WHEN 'users' THEN RETURN p_action IN ('create','edit');
        WHEN 'roles','stages','custom_fields','workflows','automations','hierarchy','expense_rates'
            THEN RETURN p_action IN ('create','edit','delete');
        WHEN 'settings','workspace','labels' THEN RETURN p_action = 'edit';
        ELSE RETURN false;
    END CASE;
END;
$$;

CREATE OR REPLACE FUNCTION seed_workspace_permission_registry()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET row_security = off AS $$
BEGIN
    INSERT INTO permissions(workspace_id,key,module,action)
    SELECT NEW.id,m.name||'.'||a.name,m.name,a.name
    FROM (VALUES
        ('users'),('roles'),('stages'),('settings'),('custom_fields'),
        ('workflows'),('automations'),('workspace'),('hierarchy'),('expense_rates'),
        ('audit_logs'),('labels'),('internal_divisions')
    ) AS m(name)
    CROSS JOIN (VALUES ('view'),('create'),('edit'),('delete'),('approve'),('export')) AS a(name)
    ON CONFLICT (workspace_id,key) DO NOTHING;
    RETURN NEW;
END;
$$;

INSERT INTO permissions(workspace_id,key,module,action)
SELECT cw.id,'automations.'||a.name,'automations',a.name
FROM client_workspaces cw
CROSS JOIN (VALUES ('view'),('create'),('edit'),('delete'),('approve'),('export')) AS a(name)
ON CONFLICT (workspace_id,key) DO NOTHING;

INSERT INTO role_permissions(role_id,permission_key,workspace_id)
SELECT r.id,p.key,r.workspace_id FROM roles r
JOIN permissions p ON p.workspace_id=r.workspace_id AND p.module='automations'
WHERE default_role_permission_allowed(r.base_role,p.module,p.action)
ON CONFLICT (role_id,permission_key) DO NOTHING;

-- Existing administrator roles and the default template used for new workspaces.
UPDATE roles
SET menus=COALESCE(menus,'[]'::jsonb)||'["automations"]'::jsonb
WHERE base_role IN ('super_admin','hr_admin')
  AND NOT COALESCE(menus,'[]'::jsonb) ? 'automations';

COMMIT;
