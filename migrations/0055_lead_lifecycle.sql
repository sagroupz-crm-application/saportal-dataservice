-- 0055_lead_lifecycle.sql
-- Salesforce-style pre-opportunity lead lifecycle. Existing customer,
-- opportunity, user and transaction data is preserved.
BEGIN;

CREATE TABLE IF NOT EXISTS sales_leads (
    id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id             uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id                   uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    company_name             text NOT NULL,
    contact_name             text,
    job_title                text,
    email                    text,
    phone                    text,
    industry                 text,
    source                   text NOT NULL DEFAULT 'manual',
    status                   text NOT NULL DEFAULT 'new'
        CHECK (status IN ('new','contacted','qualified','unqualified','converted')),
    rating                   text NOT NULL DEFAULT 'warm'
        CHECK (rating IN ('cold','warm','hot')),
    score                    integer NOT NULL DEFAULT 0 CHECK (score BETWEEN 0 AND 100),
    estimated_value          numeric(14,2) CHECK (estimated_value IS NULL OR estimated_value >= 0),
    owner_id                 uuid REFERENCES users(id) ON DELETE SET NULL,
    next_follow_up_at        timestamptz,
    notes                    text,
    converted_customer_org_id uuid REFERENCES organizations(id) ON DELETE SET NULL,
    converted_project_id     uuid REFERENCES projects(id) ON DELETE SET NULL,
    converted_at             timestamptz,
    converted_by             uuid REFERENCES users(id) ON DELETE SET NULL,
    created_by               uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by               uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at               timestamptz NOT NULL DEFAULT now(),
    updated_at               timestamptz NOT NULL DEFAULT now(),
    CHECK (status <> 'converted' OR (converted_customer_org_id IS NOT NULL AND converted_project_id IS NOT NULL AND converted_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS sales_leads_workspace_status_idx
    ON sales_leads(workspace_id,status,updated_at DESC);
CREATE INDEX IF NOT EXISTS sales_leads_org_owner_idx
    ON sales_leads(org_id,owner_id,status);
CREATE INDEX IF NOT EXISTS sales_leads_follow_up_idx
    ON sales_leads(workspace_id,next_follow_up_at)
    WHERE next_follow_up_at IS NOT NULL AND status NOT IN ('converted','unqualified');
CREATE UNIQUE INDEX IF NOT EXISTS sales_leads_converted_project_key
    ON sales_leads(converted_project_id) WHERE converted_project_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS lead_activities (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id      uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id            uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    lead_id           uuid NOT NULL REFERENCES sales_leads(id) ON DELETE CASCADE,
    kind              text NOT NULL DEFAULT 'note'
        CHECK (kind IN ('note','call','email','meeting','follow_up','status','assignment','conversion','system')),
    body              text NOT NULL,
    occurred_at       timestamptz NOT NULL DEFAULT now(),
    next_follow_up_at timestamptz,
    created_by        uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS lead_activities_lead_idx
    ON lead_activities(lead_id,occurred_at DESC,created_at DESC);

ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS source_lead_id uuid REFERENCES sales_leads(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX IF NOT EXISTS projects_source_lead_key
    ON projects(source_lead_id) WHERE source_lead_id IS NOT NULL;

ALTER TABLE sales_leads ENABLE ROW LEVEL SECURITY;
ALTER TABLE sales_leads FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON sales_leads;
CREATE POLICY workspace_isolation ON sales_leads
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

ALTER TABLE lead_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE lead_activities FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON lead_activities;
CREATE POLICY workspace_isolation ON lead_activities
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

-- Dynamic role navigation follows the existing Opportunities grant. No role or
-- business record is removed; clients can still revoke Leads independently.
UPDATE roles
SET menus = COALESCE(menus,'[]'::jsonb) || '["leads"]'::jsonb,
    updated_at = now()
WHERE COALESCE(menus,'[]'::jsonb) ? 'opportunities'
  AND NOT COALESCE(menus,'[]'::jsonb) ? 'leads';

COMMIT;
