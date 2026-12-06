BEGIN;

-- Every workspace receives the complete module and appearance model. Existing
-- client choices win, except Operations is opt-in for the cleaned SA workspace.
UPDATE client_workspaces
SET settings = jsonb_build_object(
        'timezone','Asia/Kolkata','locale','en-IN','currency','INR','date_format','DD/MM/YYYY'
    ) || settings || jsonb_build_object(
        'features', jsonb_build_object(
            'sales',true,'attendance',true,'leaves',true,'payroll',true,
            'claims',true,'timesheets',true,'field_tracking',true,'operations',false,
            'reports',true,'ai',true,'notifications',true
        ) || COALESCE(settings->'features','{}'::jsonb) ||
            CASE WHEN code='SA' THEN '{"operations":false}'::jsonb ELSE '{}'::jsonb END,
        'appearance', jsonb_build_object(
            'accent','#c81e32','density','comfortable','navigation','expanded'
        ) || COALESCE(settings->'appearance','{}'::jsonb)
    ), updated_at = now();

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
    v_settings jsonb;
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
    v_settings := jsonb_build_object(
        'timezone','Asia/Kolkata','locale','en-IN','currency','INR','date_format','DD/MM/YYYY'
    ) || COALESCE(p_settings,'{}'::jsonb) || jsonb_build_object(
        'features', jsonb_build_object(
            'sales',true,'attendance',true,'leaves',true,'payroll',true,
            'claims',true,'timesheets',true,'field_tracking',true,'operations',false,
            'reports',true,'ai',true,'notifications',true
        ) || COALESCE(p_settings->'features','{}'::jsonb),
        'appearance', jsonb_build_object(
            'accent','#c81e32','density','comfortable','navigation','expanded'
        ) || COALESCE(p_settings->'appearance','{}'::jsonb)
    );
    SELECT home_org_id INTO v_home FROM client_workspaces WHERE id = v_default;
    INSERT INTO client_workspaces(id,code,name,settings) VALUES(v_ws,upper(p_code),trim(p_name),v_settings);
    INSERT INTO organizations(id,name,workspace_id,is_workspace_root,settings)
    VALUES(v_org,trim(p_name)||' Workspace',v_ws,true,'{}'::jsonb);
    UPDATE client_workspaces SET home_org_id=v_org WHERE id=v_ws;
    INSERT INTO roles(workspace_id,name,description,base_role,menus,is_system)
    SELECT v_ws,name,description,base_role,menus,is_system FROM roles
    WHERE workspace_id=v_default AND base_role='super_admin';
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
