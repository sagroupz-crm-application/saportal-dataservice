-- 0037_separate_customer_internal_orgs.sql
-- Sales organizations are external customer companies. Users belong to a
-- separate internal division tree rooted at the client's workspace organization.
-- Existing records and transaction references are preserved.

BEGIN;

ALTER TABLE organizations
    ADD COLUMN IF NOT EXISTS kind text NOT NULL DEFAULT 'internal';

-- Workspace roots and every division already assigned to a user are internal.
-- Remaining legacy organization-master records are Sales customer companies.
UPDATE organizations o
SET kind = 'internal'
WHERE o.is_workspace_root
   OR EXISTS (SELECT 1 FROM users u WHERE u.org_id = o.id);

UPDATE organizations o
SET kind = 'customer'
WHERE NOT o.is_workspace_root
  AND NOT EXISTS (SELECT 1 FROM users u WHERE u.org_id = o.id);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'organizations_kind_check'
    ) THEN
        ALTER TABLE organizations
            ADD CONSTRAINT organizations_kind_check CHECK (kind IN ('internal', 'customer'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS organizations_workspace_kind_idx
    ON organizations(workspace_id, kind, status);

-- Root names are unique inside one client and kind, not globally across SaaS
-- clients or between an internal company and an external customer.
DROP INDEX IF EXISTS organizations_root_name_key;
CREATE UNIQUE INDEX organizations_root_name_key
    ON organizations(workspace_id, kind, lower(name)) WHERE parent_id IS NULL;

-- Parent/child records must represent the same kind of organization. Internal
-- divisions default to the workspace root when no parent is supplied.
CREATE OR REPLACE FUNCTION validate_organization_tree()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_parent_workspace uuid;
    v_parent_kind text;
BEGIN
    IF NEW.is_workspace_root AND NEW.kind <> 'internal' THEN
        RAISE EXCEPTION 'workspace root must be an internal division';
    END IF;
    IF NEW.is_workspace_root AND NEW.parent_id IS NOT NULL THEN
        RAISE EXCEPTION 'workspace root cannot have a parent division';
    END IF;
    IF NEW.kind = 'internal' AND NEW.parent_id IS NULL AND NOT NEW.is_workspace_root THEN
        SELECT id INTO NEW.parent_id FROM organizations
        WHERE workspace_id = NEW.workspace_id AND is_workspace_root
        ORDER BY created_at LIMIT 1;
    END IF;
    IF NEW.parent_id IS NOT NULL THEN
        SELECT workspace_id, kind INTO v_parent_workspace, v_parent_kind
        FROM organizations WHERE id = NEW.parent_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'parent organization does not exist';
        END IF;
        IF v_parent_workspace <> NEW.workspace_id OR v_parent_kind <> NEW.kind THEN
            RAISE EXCEPTION 'parent and child organizations must have the same workspace and kind';
        END IF;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS organizations_tree_guard ON organizations;
CREATE TRIGGER organizations_tree_guard
BEFORE INSERT OR UPDATE OF parent_id, workspace_id, kind, is_workspace_root ON organizations
FOR EACH ROW EXECUTE FUNCTION validate_organization_tree();

-- Users may only be assigned to internal divisions in their own workspace.
CREATE OR REPLACE FUNCTION validate_user_internal_division()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_workspace uuid;
    v_kind text;
BEGIN
    SELECT workspace_id, kind INTO v_workspace, v_kind
    FROM organizations WHERE id = NEW.org_id;
    IF NOT FOUND OR v_workspace <> NEW.workspace_id OR v_kind <> 'internal' THEN
        RAISE EXCEPTION 'user organization must be an internal division in the same workspace';
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS users_internal_division_guard ON users;
CREATE TRIGGER users_internal_division_guard
BEFORE INSERT OR UPDATE OF org_id, workspace_id ON users
FOR EACH ROW EXECUTE FUNCTION validate_user_internal_division();

-- Requested SA internal structure. This is configuration, not transactional
-- demo data. Do not rename a root that an administrator has already changed.
UPDATE organizations
SET name = 'SA Group'
WHERE workspace_id = '00000000-0000-0000-0000-000000000101'
  AND is_workspace_root AND name = 'LnT';

INSERT INTO organizations(name, parent_id, workspace_id, kind, settings)
SELECT 'SA Sales', root.id, root.workspace_id, 'internal', '{}'::jsonb
FROM organizations root
WHERE root.workspace_id = '00000000-0000-0000-0000-000000000101'
  AND root.is_workspace_root
  AND NOT EXISTS (
      SELECT 1 FROM organizations child
      WHERE child.parent_id = root.id AND lower(child.name) = 'sa sales'
  );

-- Dynamic role menus need an explicit grant for the new administration page.
UPDATE roles
SET menus = CASE WHEN COALESCE(menus, '[]'::jsonb) ? 'internal-organizations'
                 THEN menus ELSE COALESCE(menus, '[]'::jsonb) || '["internal-organizations"]'::jsonb END,
    updated_at = now()
WHERE base_role IN ('super_admin', 'hr_admin');

COMMIT;
