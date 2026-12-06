-- Administration Phase 1 Part B1: workspace-configurable terminology.
-- Additive on populated databases. Existing labels are preserved on reruns.
-- Rollback note: remove the trigger/function, then drop workspace_labels only
-- after all application versions using configurable terminology are stopped.
BEGIN;

CREATE TABLE IF NOT EXISTS workspace_labels (
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    key          text NOT NULL,
    singular     text NOT NULL,
    plural       text NOT NULL,
    updated_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, key),
    CONSTRAINT workspace_labels_key_check CHECK (key IN (
        'opportunity','customer','visit','segment','vertical',
        'internal_division','lead','manager','employee','claim','beat_plan'
    )),
    CONSTRAINT workspace_labels_value_check CHECK (
        length(btrim(singular)) BETWEEN 1 AND 80 AND
        length(btrim(plural)) BETWEEN 1 AND 80
    )
);

ALTER TABLE workspace_labels ENABLE ROW LEVEL SECURITY;
ALTER TABLE workspace_labels FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON workspace_labels;
CREATE POLICY workspace_isolation ON workspace_labels
    USING (workspace_id = current_workspace_id())
    WITH CHECK (workspace_id = current_workspace_id());

CREATE OR REPLACE FUNCTION seed_workspace_labels()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET row_security = off AS $$
BEGIN
    INSERT INTO workspace_labels (workspace_id, key, singular, plural)
    SELECT NEW.id, v.key, v.singular, v.plural
    FROM (VALUES
        ('opportunity','Opportunity','Opportunities'),
        ('customer','Customer','Customers'),
        ('visit','Visit','Visits'),
        ('segment','Segment','Segments'),
        ('vertical','Vertical','Verticals'),
        ('internal_division','Internal Division','Internal Divisions'),
        ('lead','Lead','Leads'),
        ('manager','Manager','Managers'),
        ('employee','Employee','Employees'),
        ('claim','Expense Claim','Expense Claims'),
        ('beat_plan','Beat Plan','Beat Plans')
    ) AS v(key,singular,plural)
    ON CONFLICT (workspace_id,key) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS client_workspace_seed_labels ON client_workspaces;
CREATE TRIGGER client_workspace_seed_labels
AFTER INSERT ON client_workspaces
FOR EACH ROW EXECUTE FUNCTION seed_workspace_labels();

INSERT INTO workspace_labels (workspace_id, key, singular, plural)
SELECT cw.id, v.key, v.singular, v.plural
FROM client_workspaces cw
CROSS JOIN (VALUES
    ('opportunity','Opportunity','Opportunities'),
    ('customer','Customer','Customers'),
    ('visit','Visit','Visits'),
    ('segment','Segment','Segments'),
    ('vertical','Vertical','Verticals'),
    ('internal_division','Internal Division','Internal Divisions'),
    ('lead','Lead','Leads'),
    ('manager','Manager','Managers'),
    ('employee','Employee','Employees'),
    ('claim','Expense Claim','Expense Claims'),
    ('beat_plan','Beat Plan','Beat Plans')
) AS v(key,singular,plural)
ON CONFLICT (workspace_id,key) DO NOTHING;

COMMIT;
