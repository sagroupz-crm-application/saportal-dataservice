-- Administration Part B6: workspace-owned, atomic document number series.
-- Existing document numbers are not modified. Without an active series, services
-- retain their legacy generator. Rollback: drop allocate_number_series(uuid,text,jsonb),
-- drop number_series, and drop claims.claim_number / payslips.payslip_number after
-- removing their unique indexes and restoring the previous service builds.
BEGIN;

CREATE TABLE number_series (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    document_type text NOT NULL CHECK (document_type IN ('opportunity','quotation','order','claim','payslip','employee_code')),
    prefix text NOT NULL DEFAULT '',
    company_code text NOT NULL DEFAULT '',
    padding integer NOT NULL DEFAULT 6 CHECK (padding BETWEEN 1 AND 12),
    next_value bigint NOT NULL DEFAULT 1 CHECK (next_value >= 1),
    reset_policy text NOT NULL DEFAULT 'never' CHECK (reset_policy IN ('never','yearly','monthly','financial_year')),
    format_template text NOT NULL DEFAULT '{prefix}-{company}-{yyyy}-{seq}',
    period_key text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(workspace_id, document_type),
    CHECK (length(format_template) BETWEEN 1 AND 200),
    CHECK (position('{seq}' IN format_template) > 0)
);

ALTER TABLE number_series ENABLE ROW LEVEL SECURITY;
ALTER TABLE number_series FORCE ROW LEVEL SECURITY;
CREATE POLICY workspace_isolation ON number_series
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());
CREATE INDEX number_series_workspace_idx ON number_series(workspace_id, document_type);

ALTER TABLE claims ADD COLUMN claim_number text;
CREATE UNIQUE INDEX claims_org_claim_number_key ON claims(org_id, claim_number)
    WHERE claim_number IS NOT NULL;

ALTER TABLE payslips ADD COLUMN payslip_number text;
CREATE UNIQUE INDEX payslips_org_payslip_number_key ON payslips(org_id, payslip_number)
    WHERE payslip_number IS NOT NULL;

-- The row lock and counter update execute in the caller's OrgTx. Concurrent
-- allocators serialize on one workspace/document row; a failed business insert
-- rolls its allocation back with the rest of the transaction.
CREATE OR REPLACE FUNCTION allocate_number_series(
    p_org_id uuid,
    p_document_type text,
    p_context jsonb DEFAULT '{}'::jsonb
) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    series number_series%ROWTYPE;
    v_workspace uuid;
    v_timezone text;
    v_instant timestamptz;
    v_local timestamp;
    v_period text;
    v_sequence bigint;
    v_fy_start integer;
    v_fy text;
    v_result text;
BEGIN
    IF p_context IS NULL OR jsonb_typeof(p_context)<>'object' THEN
        RAISE EXCEPTION 'number-series context must be a JSON object' USING ERRCODE='23514';
    END IF;
    v_workspace:=client_workspace_id(p_org_id);
    SELECT COALESCE(NULLIF(settings->>'timezone',''),'UTC') INTO v_timezone
        FROM client_workspaces WHERE id=v_workspace;
    v_timezone:=COALESCE(v_timezone,'UTC');
    BEGIN
        v_instant:=COALESCE(NULLIF(p_context->>'date','')::timestamptz,now());
        v_local:=v_instant AT TIME ZONE v_timezone;
    EXCEPTION WHEN OTHERS THEN
        RAISE EXCEPTION 'invalid number-series date or workspace timezone' USING ERRCODE='23514';
    END;

    SELECT * INTO series FROM number_series
        WHERE workspace_id=v_workspace AND document_type=p_document_type AND is_active
        FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;

    CASE series.reset_policy
        WHEN 'yearly' THEN v_period:=to_char(v_local,'YYYY');
        WHEN 'monthly' THEN v_period:=to_char(v_local,'YYYY-MM');
        WHEN 'financial_year' THEN v_period:=CASE WHEN EXTRACT(MONTH FROM v_local)>=4
            THEN to_char(v_local,'YYYY') ELSE to_char(v_local-interval '1 year','YYYY') END;
        ELSE v_period:='';
    END CASE;
    IF series.period_key IS NOT NULL AND series.period_key IS DISTINCT FROM v_period THEN
        v_sequence:=1;
    ELSE
        v_sequence:=series.next_value;
    END IF;

    UPDATE number_series SET next_value=v_sequence+1,period_key=v_period,updated_at=now()
        WHERE id=series.id;

    v_fy_start:=EXTRACT(YEAR FROM v_local)::integer;
    IF EXTRACT(MONTH FROM v_local)<4 THEN v_fy_start:=v_fy_start-1; END IF;
    v_fy:=lpad((v_fy_start%100)::text,2,'0')||lpad(((v_fy_start+1)%100)::text,2,'0');
    v_result:=series.format_template;
    v_result:=replace(v_result,'{prefix}',series.prefix);
    v_result:=replace(v_result,'{company}',series.company_code);
    v_result:=replace(v_result,'{yyyy}',to_char(v_local,'YYYY'));
    v_result:=replace(v_result,'{yy}',to_char(v_local,'YY'));
    v_result:=replace(v_result,'{mm}',to_char(v_local,'MM'));
    v_result:=replace(v_result,'{dd}',to_char(v_local,'DD'));
    v_result:=replace(v_result,'{fy}',v_fy);
    v_result:=replace(v_result,'{employee_code}',COALESCE(NULLIF(p_context->>'employee_code',''),'000'));
    v_result:=replace(v_result,'{segment}',COALESCE(NULLIF(p_context->>'segment',''),'G'));
    v_result:=replace(v_result,'{seq}',lpad(v_sequence::text,series.padding,'0'));
    IF length(v_result)>512 OR v_result~'[[:cntrl:]]' THEN
        RAISE EXCEPTION 'generated number is too long or contains control characters' USING ERRCODE='23514';
    END IF;
    RETURN v_result;
END $$;

COMMIT;
