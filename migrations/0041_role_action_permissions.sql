-- Administration Phase 1 Part B3: workspace-scoped action permissions.
-- Existing menu grants and base-role data-access rules remain unchanged.
-- Rollback note: remove both triggers/functions and drop role_permissions before
-- permissions, after reverting RequirePermission middleware to legacy roles.
BEGIN;

CREATE TABLE IF NOT EXISTS permissions (
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    key          text NOT NULL,
    module       text NOT NULL,
    action       text NOT NULL CHECK (action IN ('view','create','edit','delete','approve','export')),
    PRIMARY KEY (workspace_id,key),
    UNIQUE (workspace_id,module,action),
    CONSTRAINT permission_key_matches CHECK (key = module || '.' || action)
);

CREATE TABLE IF NOT EXISTS role_permissions (
    role_id        uuid NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_key text NOT NULL,
    workspace_id   uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    PRIMARY KEY (role_id,permission_key),
    FOREIGN KEY (workspace_id,permission_key) REFERENCES permissions(workspace_id,key) ON DELETE CASCADE
);

ALTER TABLE permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE permissions FORCE ROW LEVEL SECURITY;
ALTER TABLE role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE role_permissions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON permissions;
DROP POLICY IF EXISTS workspace_isolation ON role_permissions;
CREATE POLICY workspace_isolation ON permissions
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());
CREATE POLICY workspace_isolation ON role_permissions
    USING (workspace_id=current_workspace_id()) WITH CHECK (workspace_id=current_workspace_id());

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
        WHEN 'roles','stages','custom_fields','workflows','hierarchy','expense_rates'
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
        ('workflows'),('workspace'),('hierarchy'),('expense_rates'),
        ('audit_logs'),('labels'),('internal_divisions')
    ) AS m(name)
    CROSS JOIN (VALUES ('view'),('create'),('edit'),('delete'),('approve'),('export')) AS a(name)
    ON CONFLICT (workspace_id,key) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS client_workspace_seed_permissions ON client_workspaces;
CREATE TRIGGER client_workspace_seed_permissions
AFTER INSERT ON client_workspaces FOR EACH ROW EXECUTE FUNCTION seed_workspace_permission_registry();

CREATE OR REPLACE FUNCTION seed_role_action_permissions()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET row_security = off AS $$
BEGIN
    INSERT INTO role_permissions(role_id,permission_key,workspace_id)
    SELECT NEW.id,p.key,NEW.workspace_id FROM permissions p
    WHERE p.workspace_id=NEW.workspace_id
      AND default_role_permission_allowed(NEW.base_role,p.module,p.action)
    ON CONFLICT (role_id,permission_key) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS role_seed_action_permissions ON roles;
CREATE TRIGGER role_seed_action_permissions
AFTER INSERT ON roles FOR EACH ROW EXECUTE FUNCTION seed_role_action_permissions();

-- Backfill registries and existing role grants without overwriting a grant an
-- administrator may already have configured on a rerun.
INSERT INTO permissions(workspace_id,key,module,action)
SELECT cw.id,m.name||'.'||a.name,m.name,a.name
FROM client_workspaces cw
CROSS JOIN (VALUES
    ('users'),('roles'),('stages'),('settings'),('custom_fields'),
    ('workflows'),('workspace'),('hierarchy'),('expense_rates'),
    ('audit_logs'),('labels'),('internal_divisions')
) AS m(name)
CROSS JOIN (VALUES ('view'),('create'),('edit'),('delete'),('approve'),('export')) AS a(name)
ON CONFLICT (workspace_id,key) DO NOTHING;

INSERT INTO role_permissions(role_id,permission_key,workspace_id)
SELECT r.id,p.key,r.workspace_id FROM roles r
JOIN permissions p ON p.workspace_id=r.workspace_id
WHERE default_role_permission_allowed(r.base_role,p.module,p.action)
ON CONFLICT (role_id,permission_key) DO NOTHING;

CREATE INDEX IF NOT EXISTS role_permissions_workspace_key_idx ON role_permissions(workspace_id,permission_key,role_id);

COMMIT;
