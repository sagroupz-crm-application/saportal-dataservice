-- 0024_reset_all_data.sql — wipe every table except the platform skeleton
-- (organizations, roles) and the default super admin user, so a fresh
-- environment can be populated one record at a time. Re-runnable.

BEGIN;

-- 42 business tables, FK-safe via CASCADE; identities restart at 1.
TRUNCATE TABLE
    audit_logs,
    beat_plan_items,
    beat_plans,
    claim_items,
    claim_policies,
    claims,
    clients,
    closures,
    daily_logs,
    expense_rates,
    expenses,
    holidays,
    leave_requests,
    leave_types,
    notifications,
    opportunity_contacts,
    opportunity_documents,
    opportunity_items,
    opportunity_remarks,
    payslips,
    product_master,
    project_members,
    project_stages,
    projects,
    quotation_items,
    quotations,
    regularizations,
    salary_structures,
    stage_change_requests,
    stage_documents,
    stage_master,
    targets,
    timesheets,
    travel_trips,
    user_product_nodes,
    visit_comments,
    visit_gps_pings,
    visits
RESTART IDENTITY CASCADE;

-- Keep only the default super admin.
DELETE FROM users WHERE email <> 'admin@saportal.local';

COMMIT;

-- Post-checks: should return 1 / 0 rows respectively.
-- SELECT count(*) FROM users;
-- SELECT (SELECT count(*) FROM projects) + (SELECT count(*) FROM visits)
--      + (SELECT count(*) FROM claims) + (SELECT count(*) FROM daily_logs);
