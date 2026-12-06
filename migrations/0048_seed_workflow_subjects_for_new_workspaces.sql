-- Part C follow-up: provision the workflow subject registry for every new
-- client workspace. Migration 0047 backfilled only workspaces existing then.
-- Safe to re-run: both backfill and trigger use ON CONFLICT DO NOTHING.
BEGIN;

CREATE OR REPLACE FUNCTION seed_workflow_subjects(p_workspace_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET row_security=off AS $$
    INSERT INTO workflow_subjects(workspace_id,subject,label,source_table,requester_field,scope_field,status_field,status_values,custom_fields_field)
    SELECT p_workspace_id,v.subject,v.label,v.source_table,v.requester_field,v.scope_field,v.status_field,v.status_values::jsonb,v.custom_fields_field
    FROM (VALUES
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
    ) AS v(subject,label,source_table,requester_field,scope_field,status_field,status_values,custom_fields_field)
    ON CONFLICT (workspace_id,subject) DO NOTHING;
$$;
REVOKE ALL ON FUNCTION seed_workflow_subjects(uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION seed_workflow_subjects_on_workspace()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET row_security=off AS $$
BEGIN
    PERFORM seed_workflow_subjects(NEW.id);
    RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION seed_workflow_subjects_on_workspace() FROM PUBLIC;

DROP TRIGGER IF EXISTS seed_workflow_subjects ON client_workspaces;
CREATE TRIGGER seed_workflow_subjects
AFTER INSERT ON client_workspaces
FOR EACH ROW EXECUTE FUNCTION seed_workflow_subjects_on_workspace();

SELECT seed_workflow_subjects(id) FROM client_workspaces;

COMMIT;
