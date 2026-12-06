-- Administration Part C: versioned, rule-based workflow engine.
-- Existing workflow_rules and in-flight requests remain intact. New instances
-- pin definition_id and definition_version for life.
-- Rollback: restore the previous service builds, drop the work-queue and start
-- functions, then drop the new workflow tables and workflow_approval_status
-- columns added below. Do not roll back when live workflow history is required.
BEGIN;

CREATE TABLE workflow_subjects (
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    subject text NOT NULL,
    label text NOT NULL,
    source_table text,
    requester_field text,
    scope_field text NOT NULL DEFAULT 'org_id',
    status_field text,
    status_values jsonb NOT NULL DEFAULT '{}'::jsonb,
    custom_fields_field text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(workspace_id, subject),
    CHECK (subject ~ '^[a-z][a-z0-9_]+$')
);
ALTER TABLE workflow_subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_subjects FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_subjects
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE workflow_definition (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    subject text NOT NULL,
    name text NOT NULL,
    version integer NOT NULL DEFAULT 1 CHECK (version > 0),
    status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','active','archived')),
    created_by uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(org_id, subject, version)
);
CREATE UNIQUE INDEX workflow_one_active ON workflow_definition(org_id, subject) WHERE status='active';
ALTER TABLE workflow_definition ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_definition FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_definition
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE workflow_step (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    definition_id uuid NOT NULL REFERENCES workflow_definition(id) ON DELETE CASCADE,
    step_order integer NOT NULL CHECK (step_order > 0),
    type text NOT NULL CHECK (type IN ('approval','condition','parallel','action')),
    label text NOT NULL,
    config jsonb NOT NULL DEFAULT '{}'::jsonb,
    is_active boolean NOT NULL DEFAULT true,
    UNIQUE(definition_id, step_order),
    CHECK (jsonb_typeof(config)='object')
);
ALTER TABLE workflow_step ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_step FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_step
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE workflow_instance (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    subject text NOT NULL,
    record_id uuid NOT NULL,
    definition_id uuid NOT NULL REFERENCES workflow_definition(id) ON DELETE RESTRICT,
    definition_version integer NOT NULL,
    requester_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    current_step_id uuid REFERENCES workflow_step(id) ON DELETE SET NULL,
    state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','approved','rejected','sent_back','withdrawn','escalated')),
    record_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
    attempt integer NOT NULL DEFAULT 1 CHECK (attempt > 0),
    started_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (jsonb_typeof(record_snapshot)='object')
);
CREATE INDEX workflow_instance_record ON workflow_instance(workspace_id, subject, record_id, started_at DESC);
CREATE INDEX workflow_instance_queue ON workflow_instance(state, current_step_id) WHERE state IN ('pending','escalated');
CREATE UNIQUE INDEX workflow_one_open_instance ON workflow_instance(workspace_id, subject, record_id)
    WHERE state IN ('pending','sent_back','escalated');
ALTER TABLE workflow_instance ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_instance FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_instance
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE workflow_task (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    instance_id uuid NOT NULL REFERENCES workflow_instance(id) ON DELETE CASCADE,
    step_id uuid NOT NULL REFERENCES workflow_step(id) ON DELETE RESTRICT,
    assignee_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    delegated_from uuid REFERENCES users(id) ON DELETE SET NULL,
    branch_key text NOT NULL DEFAULT '',
    branch_mode text NOT NULL DEFAULT 'any_one' CHECK (branch_mode IN ('any_one','all')),
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','approved','rejected','sent_back','skipped','delegated')),
    due_at timestamptz,
    decided_at timestamptz,
    comment text,
    attempt integer NOT NULL DEFAULT 1,
    last_reminded_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX workflow_task_assignee ON workflow_task(workspace_id, assignee_id, status, due_at);
CREATE INDEX workflow_task_instance ON workflow_task(instance_id, step_id, attempt, status);
CREATE INDEX workflow_task_due ON workflow_task(due_at) WHERE status='open' AND due_at IS NOT NULL;
ALTER TABLE workflow_task ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_task FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_task
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE workflow_event (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    instance_id uuid NOT NULL REFERENCES workflow_instance(id) ON DELETE CASCADE,
    event_type text NOT NULL,
    actor_id uuid REFERENCES users(id) ON DELETE SET NULL,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (jsonb_typeof(payload)='object')
);
CREATE INDEX workflow_event_instance ON workflow_event(instance_id, created_at, id);
ALTER TABLE workflow_event ENABLE ROW LEVEL SECURITY;
ALTER TABLE workflow_event FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON workflow_event
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

CREATE TABLE approval_delegation (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    delegator_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    delegate_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    from_date date NOT NULL,
    to_date date NOT NULL,
    subjects text[] NOT NULL DEFAULT '{}',
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (delegator_id<>delegate_id),
    CHECK (to_date>=from_date)
);
CREATE INDEX approval_delegation_lookup ON approval_delegation(workspace_id, delegator_id, is_active, from_date, to_date);
ALTER TABLE approval_delegation ENABLE ROW LEVEL SECURITY;
ALTER TABLE approval_delegation FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON approval_delegation
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

-- Newer operational subjects use a separate approval state so their native
-- lifecycle (for example order fulfilment or visit completion) is not overloaded.
ALTER TABLE clients ADD COLUMN workflow_approval_status text;
ALTER TABLE quotations ADD COLUMN workflow_approval_status text;
ALTER TABLE sales_orders ADD COLUMN workflow_approval_status text;
ALTER TABLE daily_logs ADD COLUMN workflow_approval_status text;
ALTER TABLE visits ADD COLUMN workflow_approval_status text;
ALTER TABLE beat_plans ADD COLUMN workflow_approval_status text;
ALTER TABLE payslips ADD COLUMN workflow_approval_status text;
ALTER TABLE expense_rates ADD COLUMN workflow_approval_status text;

INSERT INTO workflow_subjects(workspace_id,subject,label,source_table,requester_field,scope_field,status_field,status_values,custom_fields_field)
SELECT cw.id,v.subject,v.label,v.source_table,v.requester_field,v.scope_field,v.status_field,v.status_values::jsonb,v.custom_fields_field
FROM client_workspaces cw CROSS JOIN (VALUES
('opportunity','Opportunity','projects','salesperson_id','org_id','approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"pending","withdrawn":"rejected"}','custom_fields'),
('expense_claim','Expense claim','claims','user_id','org_id','status','{"pending":"submitted","approved":"tier2_approved","rejected":"rejected","sent_back":"draft","withdrawn":"rejected"}','custom_fields'),
('leave_request','Leave request','leave_requests','user_id','org_id','status','{"pending":"pending_lead","approved":"approved","rejected":"rejected","sent_back":"rejected","withdrawn":"cancelled"}','custom_fields'),
('travel_trip','Travel trip','travel_trips','user_id','org_id','status','{"pending":"submitted","approved":"approved","rejected":"rejected","sent_back":"draft","withdrawn":"rejected"}',NULL),
('timesheet_week','Timesheet week','timesheet_submissions','user_id','org_id','status','{"pending":"submitted","approved":"approved","rejected":"rejected","sent_back":"rejected","withdrawn":"rejected"}',NULL),
('customer','Customer','clients','created_by','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}','custom_fields'),
('quotation','Quotation','quotations','created_by','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}','custom_fields'),
('order','Order','sales_orders','owner_id','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}','custom_fields'),
('attendance_regularization','Attendance regularization','daily_logs','user_id','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}',NULL),
('visit','Visit','visits','user_id','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}','custom_fields'),
('beat_plan','Beat plan','beat_plans','user_id','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}',NULL),
('payroll_run','Payroll run','payslips','user_id','org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}',NULL),
('expense_rate_change','Expense rate change','expense_rates',NULL,'org_id','workflow_approval_status','{"pending":"pending","approved":"approved","rejected":"rejected","sent_back":"sent_back","withdrawn":"withdrawn"}',NULL)
) AS v(subject,label,source_table,requester_field,scope_field,status_field,status_values,custom_fields_field);

-- Convert each existing organization's linear rules into an active version 1.
-- The legacy rows remain as the compatibility path for already-routed records.
INSERT INTO workflow_definition(workspace_id,org_id,subject,name,version,status)
SELECT wr.workspace_id,wr.org_id,
       CASE wr.request_type WHEN 'claim' THEN 'expense_claim' WHEN 'leave' THEN 'leave_request'
            WHEN 'travel' THEN 'travel_trip' WHEN 'timesheet' THEN 'timesheet_week' ELSE 'opportunity' END,
       'Migrated approval workflow',1,'active'
FROM workflow_rules wr
WHERE wr.workspace_id IS NOT NULL
GROUP BY wr.workspace_id,wr.org_id,wr.request_type;

INSERT INTO workflow_step(workspace_id,definition_id,step_order,type,label,config,is_active)
SELECT wd.workspace_id,wd.id,row_number() OVER(PARTITION BY wd.id ORDER BY wr.step_order,wr.id), 'approval',
       COALESCE(NULLIF(wr.label,''),'Approval '||wr.step_order),
       jsonb_strip_nulls(jsonb_build_object(
         'approver',jsonb_build_object('type',CASE wr.approver_type WHEN 'user' THEN 'person' WHEN 'manager' THEN 'reporting_manager'
              WHEN 'unit_manager' THEN 'org_unit_manager' ELSE 'role' END,
              'ref',COALESCE(wr.approver_role,wr.approver_user_id::text,wr.unit_id::text,'')),
         'mode','any_one',
         'condition',CASE WHEN wr.min_amount IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('all',jsonb_build_array(jsonb_build_object('field','amount','op','>=','value',wr.min_amount))) END,
         'sla_hours',24,'on_sla_breach','remind','allow_send_back',true,
         'skip_if_requester_is_approver',true,'skip_if_already_approved',true
       )),wr.is_active
FROM workflow_rules wr
JOIN workflow_definition wd ON wd.org_id=wr.org_id AND wd.version=1 AND wd.status='active'
 AND wd.subject=CASE wr.request_type WHEN 'claim' THEN 'expense_claim' WHEN 'leave' THEN 'leave_request'
       WHEN 'travel' THEN 'travel_trip' WHEN 'timesheet' THEN 'timesheet_week' ELSE 'opportunity' END;

-- Called inside the submitting service's OrgTx. A NULL result means no active
-- definition and therefore the module's legacy behavior remains in force.
CREATE FUNCTION start_workflow_instance(p_org_id uuid,p_subject text,p_record_id uuid,p_requester_id uuid)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_def workflow_definition%ROWTYPE; v_id uuid; v_workspace uuid;
BEGIN
    v_workspace:=client_workspace_id(p_org_id);
    SELECT * INTO v_def FROM workflow_definition
      WHERE org_id=p_org_id AND subject=p_subject AND status='active';
    IF NOT FOUND THEN RETURN NULL; END IF;
    INSERT INTO workflow_instance(workspace_id,org_id,subject,record_id,definition_id,definition_version,requester_id)
      VALUES(v_workspace,p_org_id,p_subject,p_record_id,v_def.id,v_def.version,p_requester_id)
      ON CONFLICT DO NOTHING RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      SELECT id INTO v_id FROM workflow_instance
       WHERE workspace_id=v_workspace AND subject=p_subject AND record_id=p_record_id
         AND state IN ('pending','sent_back','escalated') ORDER BY started_at DESC LIMIT 1;
    END IF;
    RETURN v_id;
END $$;

-- Discovery is security-definer only for the background worker. Every actual
-- state change runs inside OrgTx and rechecks workspace and current state.
CREATE FUNCTION workflow_pending_instances() RETURNS TABLE(id uuid,org_id uuid)
LANGUAGE sql SECURITY DEFINER SET row_security=off AS $$
  SELECT id,org_id FROM workflow_instance WHERE state='pending' AND current_step_id IS NULL ORDER BY started_at LIMIT 100;
$$;
CREATE FUNCTION workflow_due_tasks() RETURNS TABLE(id uuid,org_id uuid)
LANGUAGE sql SECURITY DEFINER SET row_security=off AS $$
  SELECT id,org_id FROM workflow_task WHERE status='open' AND due_at IS NOT NULL AND due_at<=now() ORDER BY due_at LIMIT 100;
$$;
REVOKE ALL ON FUNCTION workflow_pending_instances() FROM PUBLIC;
REVOKE ALL ON FUNCTION workflow_due_tasks() FROM PUBLIC;

COMMIT;
