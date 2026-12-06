-- 0002_relax_org_user_fks.sql — run on an EXISTING saportal database.
-- organizations become a pure grouping tree (projects / reports / analytics);
-- users stay independent (role-driven visibility). Deleting an organization
-- re-roots its children and cascades to its business data; user reference
-- fields (created_by, approvers, manager) become NULL instead of blocking.

BEGIN;

-- ── users: org membership is a mapping, not a hard FK ──────────────────────
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_org_id_fkey;
CREATE INDEX IF NOT EXISTS users_org ON users (org_id);
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_manager_id_fkey;
ALTER TABLE users ADD CONSTRAINT users_manager_id_fkey
    FOREIGN KEY (manager_id) REFERENCES users(id) ON DELETE SET NULL;

-- ── organization tree: deleting a parent re-roots children ─────────────────
ALTER TABLE organizations DROP CONSTRAINT IF EXISTS organizations_parent_id_fkey;
ALTER TABLE organizations ADD CONSTRAINT organizations_parent_id_fkey
    FOREIGN KEY (parent_id) REFERENCES organizations(id) ON DELETE SET NULL;

-- ── org-owned business data cascades with its organization ─────────────────
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'expense_rates','clients','projects','project_members','project_stages',
        'stage_documents','daily_logs','visits','visit_comments','visit_gps_pings',
        'travel_trips','expenses','claims','claim_items','targets','closures',
        'timesheets','notifications','audit_logs']
    LOOP
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT IF EXISTS %I;', t, t || '_org_id_fkey');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I FOREIGN KEY (org_id) REFERENCES organizations(id) ON DELETE CASCADE;', t, t || '_org_id_fkey');
    END LOOP;
END $$;

-- ── ownership FKs to users cascade (a user's own records go with them) ─────
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'project_members','daily_logs','visits','visit_comments','travel_trips',
        'expenses','claims','targets','closures','timesheets','notifications']
    LOOP
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT IF EXISTS %I;', t, t || '_user_id_fkey');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;', t, t || '_user_id_fkey');
    END LOOP;
END $$;

-- ── creator/reference fields: nullable + SET NULL ──────────────────────────
ALTER TABLE clients         ALTER COLUMN created_by  DROP NOT NULL;
ALTER TABLE projects        ALTER COLUMN created_by  DROP NOT NULL;
ALTER TABLE stage_documents ALTER COLUMN uploaded_by DROP NOT NULL;
ALTER TABLE targets         ALTER COLUMN created_by  DROP NOT NULL;

DO $$
DECLARE r RECORD;
BEGIN
    FOR r IN
        SELECT c.relname AS tbl, a.attname AS col
        FROM pg_attribute a
        JOIN pg_class c ON c.oid = a.attrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND a.attnum > 0 AND NOT a.attisdropped
          AND a.attname IN ('created_by','uploaded_by','completed_by','lead_by','hr_by',
                            'approved_by','tier1_by','tier2_by')
    LOOP
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT IF EXISTS %I;', r.tbl, r.tbl || '_' || r.col || '_fkey');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES users(id) ON DELETE SET NULL;',
                       r.tbl, r.tbl || '_' || r.col || '_fkey', r.col);
    END LOOP;
END $$;

-- ── optional project/client references detach instead of blocking ──────────
DO $$
DECLARE r RECORD;
BEGIN
    FOR r IN
        SELECT c.relname AS tbl, a.attname AS col, tc.relname AS ref
        FROM pg_attribute a
        JOIN pg_class c ON c.oid = a.attrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN pg_class tc ON tc.relname = CASE a.attname WHEN 'project_id' THEN 'projects' ELSE 'clients' END
        WHERE n.nspname = 'public' AND a.attnum > 0 AND NOT a.attisdropped
          AND a.attname IN ('project_id','client_id')
          AND c.relname IN ('visits','closures')
    LOOP
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT IF EXISTS %I;', r.tbl, r.tbl || '_' || r.col || '_fkey');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES %I(id) ON DELETE SET NULL;',
                       r.tbl, r.tbl || '_' || r.col || '_fkey', r.col, r.ref);
    END LOOP;
END $$;

-- ── claim items go with their expense ──────────────────────────────────────
ALTER TABLE claim_items DROP CONSTRAINT IF EXISTS claim_items_expense_id_fkey;
ALTER TABLE claim_items ADD CONSTRAINT claim_items_expense_id_fkey
    FOREIGN KEY (expense_id) REFERENCES expenses(id) ON DELETE CASCADE;

COMMIT;
