-- Administration Part B5: workspace custom fields, safe validation and defaults.
-- Existing definitions and JSON values are preserved; legacy claim becomes expense_claim.
BEGIN;

ALTER TABLE field_definitions DROP CONSTRAINT IF EXISTS field_definitions_entity_check;
UPDATE field_definitions SET entity='expense_claim' WHERE entity='claim';
ALTER TABLE field_definitions ADD CONSTRAINT field_definitions_entity_check CHECK
    (entity IN ('opportunity','user','expense_claim','visit','customer','product','quotation','order','leave_request')) NOT VALID;
ALTER TABLE field_definitions VALIDATE CONSTRAINT field_definitions_entity_check;

ALTER TABLE field_definitions DROP CONSTRAINT IF EXISTS field_definitions_field_type_check;
ALTER TABLE field_definitions ADD CONSTRAINT field_definitions_field_type_check CHECK
    (field_type IN ('text','textarea','number','date','time','datetime','select','multiselect','boolean','url','currency','file','lookup','user','formula')) NOT VALID;
ALTER TABLE field_definitions VALIDATE CONSTRAINT field_definitions_field_type_check;

ALTER TABLE field_definitions
    ADD COLUMN IF NOT EXISTS section text NOT NULL DEFAULT 'Additional fields',
    ADD COLUMN IF NOT EXISTS default_value jsonb,
    ADD COLUMN IF NOT EXISTS validation_rules jsonb NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS conditional_visibility jsonb NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS lookup_entity text,
    ADD COLUMN IF NOT EXISTS formula text,
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE organizations ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE product_master ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE quotations ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE sales_orders ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE leave_requests ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE field_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE field_definitions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON field_definitions;
CREATE POLICY workspace_isolation ON field_definitions
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

DROP INDEX IF EXISTS field_definitions_workspace_entity_name_key;
CREATE UNIQUE INDEX field_definitions_workspace_entity_name_key
    ON field_definitions(workspace_id,entity,lower(name));

CREATE OR REPLACE FUNCTION custom_field_condition_visible(condition jsonb, values_json jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    field_key text;
    operator text;
    expected jsonb;
    actual jsonb;
    actual_text text;
    expected_text text;
    actual_number numeric;
    expected_number numeric;
BEGIN
    IF condition IS NULL OR condition='{}'::jsonb THEN RETURN true; END IF;
    IF jsonb_typeof(condition)<>'object' THEN RETURN false; END IF;
    field_key:=condition->>'field';
    operator:=COALESCE(condition->>'operator','equals');
    expected:=condition->'value';
    IF field_key IS NULL OR field_key='' THEN RETURN false; END IF;
    actual:=values_json->field_key;
    actual_text:=CASE WHEN jsonb_typeof(actual)='string' THEN actual#>>'{}' ELSE actual::text END;
    expected_text:=CASE WHEN jsonb_typeof(expected)='string' THEN expected#>>'{}' ELSE expected::text END;
    CASE operator
        WHEN 'equals' THEN RETURN actual=expected OR actual_text=expected_text;
        WHEN 'not_equals' THEN RETURN NOT (actual=expected OR actual_text=expected_text);
        WHEN 'in' THEN RETURN jsonb_typeof(expected)='array' AND EXISTS(SELECT 1 FROM jsonb_array_elements(expected) item WHERE item=actual OR item#>>'{}'=actual_text);
        WHEN 'not_in' THEN RETURN jsonb_typeof(expected)='array' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(expected) item WHERE item=actual OR item#>>'{}'=actual_text);
        WHEN 'contains' THEN RETURN (jsonb_typeof(actual)='array' AND EXISTS(SELECT 1 FROM jsonb_array_elements(actual) item WHERE item=expected OR item#>>'{}'=expected_text)) OR (jsonb_typeof(actual)='string' AND position(expected_text IN actual_text)>0);
        WHEN 'empty' THEN RETURN actual IS NULL OR actual='null'::jsonb OR actual='""'::jsonb OR actual='[]'::jsonb;
        WHEN 'not_empty' THEN RETURN actual IS NOT NULL AND actual NOT IN ('null'::jsonb,'""'::jsonb,'[]'::jsonb);
        ELSE
            BEGIN
                actual_number:=actual_text::numeric;
                expected_number:=expected_text::numeric;
            EXCEPTION WHEN OTHERS THEN RETURN false;
            END;
            IF operator='gt' THEN RETURN actual_number>expected_number; END IF;
            IF operator='gte' THEN RETURN actual_number>=expected_number; END IF;
            IF operator='lt' THEN RETURN actual_number<expected_number; END IF;
            IF operator='lte' THEN RETURN actual_number<=expected_number; END IF;
            RETURN false;
    END CASE;
END $$;

CREATE OR REPLACE FUNCTION validate_custom_fields(p_workspace uuid,p_entity text,p_values jsonb)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    field_key text;
    field_value jsonb;
    definition field_definitions%ROWTYPE;
    value_text text;
    value_number numeric;
    rules jsonb;
    option_item jsonb;
BEGIN
    IF p_values IS NULL OR jsonb_typeof(p_values)<>'object' THEN
        RAISE EXCEPTION 'custom_fields must be a JSON object' USING ERRCODE='23514';
    END IF;
    FOR field_key,field_value IN SELECT key,value FROM jsonb_each(p_values) LOOP
        SELECT * INTO definition FROM field_definitions fd
            WHERE fd.workspace_id=p_workspace AND fd.entity=p_entity AND fd.name=field_key;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'unknown % custom field: %',p_entity,field_key USING ERRCODE='23514';
        END IF;
        IF definition.field_type='formula' THEN
            RAISE EXCEPTION 'formula field % is read-only',field_key USING ERRCODE='23514';
        END IF;
        IF field_value='null'::jsonb THEN CONTINUE; END IF;
        value_text:=CASE WHEN jsonb_typeof(field_value)='string' THEN field_value#>>'{}' ELSE field_value::text END;
        rules:=definition.validation_rules;
        CASE definition.field_type
            WHEN 'number' THEN
                IF jsonb_typeof(field_value)<>'number' THEN RAISE EXCEPTION '% must be a number',field_key USING ERRCODE='23514'; END IF;
            WHEN 'currency' THEN
                IF jsonb_typeof(field_value)<>'number' THEN RAISE EXCEPTION '% must be a currency amount',field_key USING ERRCODE='23514'; END IF;
            WHEN 'boolean' THEN
                IF jsonb_typeof(field_value)<>'boolean' THEN RAISE EXCEPTION '% must be true or false',field_key USING ERRCODE='23514'; END IF;
            WHEN 'select' THEN
                IF jsonb_typeof(field_value)<>'string' OR NOT (definition.options ? value_text) THEN RAISE EXCEPTION '% must be one of its configured options',field_key USING ERRCODE='23514'; END IF;
            WHEN 'multiselect' THEN
                IF jsonb_typeof(field_value)<>'array' OR EXISTS(SELECT 1 FROM jsonb_array_elements(field_value) item WHERE jsonb_typeof(item)<>'string' OR NOT (definition.options ? (item#>>'{}'))) THEN RAISE EXCEPTION '% contains an invalid option',field_key USING ERRCODE='23514'; END IF;
            WHEN 'date' THEN
                IF jsonb_typeof(field_value)<>'string' OR value_text !~ '^\d{4}-\d{2}-\d{2}$' THEN RAISE EXCEPTION '% must be an ISO date',field_key USING ERRCODE='23514'; END IF;
                BEGIN PERFORM value_text::date; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION '% must be a valid date',field_key USING ERRCODE='23514'; END;
            WHEN 'time' THEN
                IF jsonb_typeof(field_value)<>'string' OR value_text !~ '^\d{2}:\d{2}(:\d{2})?$' THEN RAISE EXCEPTION '% must be an ISO time',field_key USING ERRCODE='23514'; END IF;
                BEGIN PERFORM value_text::time; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION '% must be a valid time',field_key USING ERRCODE='23514'; END;
            WHEN 'datetime' THEN
                IF jsonb_typeof(field_value)<>'string' THEN RAISE EXCEPTION '% must be an ISO datetime',field_key USING ERRCODE='23514'; END IF;
                BEGIN PERFORM value_text::timestamptz; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION '% must be a valid datetime',field_key USING ERRCODE='23514'; END;
            WHEN 'url' THEN
                IF jsonb_typeof(field_value)<>'string' OR value_text !~* '^https?://' OR length(value_text)>2048 THEN RAISE EXCEPTION '% must be an HTTP(S) URL',field_key USING ERRCODE='23514'; END IF;
            WHEN 'file' THEN
                IF jsonb_typeof(field_value)<>'string' OR value_text !~* '^(https?://|s3://|/api/)' OR length(value_text)>2048 THEN RAISE EXCEPTION '% must be a secure file reference',field_key USING ERRCODE='23514'; END IF;
            WHEN 'lookup' THEN
                IF jsonb_typeof(field_value)<>'string' OR value_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN RAISE EXCEPTION '% must reference a workspace record',field_key USING ERRCODE='23514'; END IF;
                IF definition.lookup_entity='user' AND NOT EXISTS(SELECT 1 FROM users u WHERE u.id=value_text::uuid AND u.workspace_id=p_workspace) THEN RAISE EXCEPTION '% user does not exist in this workspace',field_key USING ERRCODE='23514'; END IF;
                IF definition.lookup_entity='customer' AND NOT EXISTS(SELECT 1 FROM organizations o WHERE o.id=value_text::uuid AND o.workspace_id=p_workspace AND o.kind='customer') THEN RAISE EXCEPTION '% customer does not exist in this workspace',field_key USING ERRCODE='23514'; END IF;
                IF definition.lookup_entity='product' AND NOT EXISTS(SELECT 1 FROM product_master pm JOIN organizations o ON o.id=pm.org_id WHERE pm.id=value_text::uuid AND o.workspace_id=p_workspace) THEN RAISE EXCEPTION '% product does not exist in this workspace',field_key USING ERRCODE='23514'; END IF;
            WHEN 'user' THEN
                IF jsonb_typeof(field_value)<>'string' OR NOT EXISTS(SELECT 1 FROM users u WHERE u.id::text=value_text AND u.workspace_id=p_workspace) THEN RAISE EXCEPTION '% user does not exist in this workspace',field_key USING ERRCODE='23514'; END IF;
            ELSE
                IF jsonb_typeof(field_value)<>'string' THEN RAISE EXCEPTION '% must be text',field_key USING ERRCODE='23514'; END IF;
        END CASE;
        IF rules ? 'min' OR rules ? 'max' THEN
            BEGIN value_number:=value_text::numeric; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION '% must be numeric for its validation rule',field_key USING ERRCODE='23514'; END;
            IF rules ? 'min' AND value_number<(rules->>'min')::numeric THEN RAISE EXCEPTION '% is below its minimum',field_key USING ERRCODE='23514'; END IF;
            IF rules ? 'max' AND value_number>(rules->>'max')::numeric THEN RAISE EXCEPTION '% exceeds its maximum',field_key USING ERRCODE='23514'; END IF;
        END IF;
        IF rules ? 'min_length' AND length(value_text)<(rules->>'min_length')::int THEN RAISE EXCEPTION '% is shorter than its minimum length',field_key USING ERRCODE='23514'; END IF;
        IF rules ? 'max_length' AND length(value_text)>(rules->>'max_length')::int THEN RAISE EXCEPTION '% exceeds its maximum length',field_key USING ERRCODE='23514'; END IF;
        IF COALESCE(rules->>'regex','')<>'' AND value_text !~ (rules->>'regex') THEN RAISE EXCEPTION '% does not match its required format',field_key USING ERRCODE='23514'; END IF;
    END LOOP;
    FOR definition IN SELECT * FROM field_definitions fd WHERE fd.workspace_id=p_workspace AND fd.entity=p_entity AND fd.is_active AND fd.required LOOP
        field_value:=p_values->definition.name;
        IF custom_field_condition_visible(definition.conditional_visibility,p_values)
           AND (field_value IS NULL OR field_value IN ('null'::jsonb,'""'::jsonb,'[]'::jsonb)) THEN
            RAISE EXCEPTION 'required custom field is missing: %',definition.name USING ERRCODE='23514';
        END IF;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION enforce_custom_fields()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    ws uuid;
    definition field_definitions%ROWTYPE;
BEGIN
    IF TG_TABLE_NAME='organizations' THEN
        IF NEW.kind<>'customer' THEN RETURN NEW; END IF;
        ws:=NEW.workspace_id;
    ELSE
        ws:=client_workspace_id(NEW.org_id);
    END IF;
    FOR definition IN SELECT * FROM field_definitions fd
        WHERE fd.workspace_id=ws AND fd.entity=TG_ARGV[0] AND fd.is_active AND fd.default_value IS NOT NULL LOOP
        IF NOT (NEW.custom_fields ? definition.name) AND definition.field_type<>'formula' THEN
            NEW.custom_fields:=NEW.custom_fields || jsonb_build_object(definition.name,definition.default_value);
        END IF;
    END LOOP;
    PERFORM validate_custom_fields(ws,TG_ARGV[0],NEW.custom_fields);
    RETURN NEW;
END $$;

DO $$
DECLARE target record;
BEGIN
    FOR target IN SELECT * FROM (VALUES
        ('projects','opportunity'),('users','user'),('claims','expense_claim'),('visits','visit'),
        ('organizations','customer'),('product_master','product'),('quotations','quotation'),
        ('sales_orders','order'),('leave_requests','leave_request')) AS items(table_name,entity) LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS validate_custom_fields ON %I',target.table_name);
        EXECUTE format('CREATE TRIGGER validate_custom_fields BEFORE INSERT OR UPDATE OF custom_fields ON %I FOR EACH ROW EXECUTE FUNCTION enforce_custom_fields(%L)',target.table_name,target.entity);
    END LOOP;
END $$;

COMMIT;
