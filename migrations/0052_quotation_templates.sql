-- Workspace-owned quotation PDF templates and immutable quotation snapshots.
-- Apply with ON_ERROR_STOP enabled. Existing quotations remain valid and use
-- the built-in standard layout until a new quotation selects a saved template.
BEGIN;

CREATE TABLE IF NOT EXISTS quotation_templates (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    name        text NOT NULL,
    description text NOT NULL DEFAULT '',
    config      jsonb NOT NULL,
    is_default  boolean NOT NULL DEFAULT false,
    is_active   boolean NOT NULL DEFAULT true,
    version     integer NOT NULL DEFAULT 1 CHECK (version > 0),
    created_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS quotation_templates_workspace_name_idx
    ON quotation_templates(workspace_id, lower(name));
CREATE UNIQUE INDEX IF NOT EXISTS quotation_templates_one_default_idx
    ON quotation_templates(workspace_id) WHERE is_default;
CREATE INDEX IF NOT EXISTS quotation_templates_workspace_active_idx
    ON quotation_templates(workspace_id, is_active, is_default, name);

ALTER TABLE quotations ADD COLUMN IF NOT EXISTS template_id uuid REFERENCES quotation_templates(id) ON DELETE SET NULL;
ALTER TABLE quotations ADD COLUMN IF NOT EXISTS template_snapshot jsonb;

ALTER TABLE quotation_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE quotation_templates FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON quotation_templates;
CREATE POLICY workspace_isolation ON quotation_templates
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

-- Seed one useful starting point only where a workspace has no templates.
-- Runtime list/create also provides this initialization for future workspaces.
INSERT INTO quotation_templates(workspace_id,name,description,config,is_default)
SELECT cw.id,
       'Standard quotation',
       'Professional A4 quotation with item pricing, terms and signature blocks.',
       '{
         "document_title":"Sales Quotation",
         "company_name":"",
         "company_subtitle":"",
         "accent_color":"#C81E32",
         "layout":"modern",
         "table_style":"striped",
         "page_size":"A4",
         "currency_code":"INR",
         "validity_days":30,
         "header_note":"",
         "footer_note":"Thank you for your business.",
         "terms":["Prices are subject to the approved price deviation policy.","This quotation reflects the items and prices at the time of creation."],
         "show_item_code":true,
         "show_opportunity":true,
         "show_salesperson":true,
         "show_custom_fields":true,
         "show_signature":true,
         "signature_label":"Authorized signatory"
       }'::jsonb,
       true
FROM client_workspaces cw
WHERE NOT EXISTS (SELECT 1 FROM quotation_templates qt WHERE qt.workspace_id=cw.id)
ON CONFLICT DO NOTHING;

-- Existing administration roles that already manage business setup receive the
-- new menu without changing any other grant. NULL menus retain legacy behavior.
UPDATE roles
SET menus = COALESCE(menus,'[]'::jsonb) || '["quotation-templates"]'::jsonb
WHERE menus IS NOT NULL
  AND menus ? 'settings'
  AND NOT menus ? 'quotation-templates';

COMMIT;

-- Rollback after restoring the previous project/AI/frontend builds:
-- ALTER TABLE quotations DROP COLUMN IF EXISTS template_snapshot;
-- ALTER TABLE quotations DROP COLUMN IF EXISTS template_id;
-- DROP TABLE IF EXISTS quotation_templates;
-- Remove quotation-templates from role menus with a reviewed workspace script.
