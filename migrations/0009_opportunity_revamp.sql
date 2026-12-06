-- 0009_opportunity_revamp.sql
-- Opportunity revamp:
--   * Opportunity number  O-{EMP}-{FY}-SA-{SEG}-{NNNN}
--       EMP = main salesperson's employee code, FY = Indian FY (2627),
--       SEG = first letter of the segment (D/P), NNNN = running number.
--   * segment_id / vertical_id / salesperson_id on projects.
--   * Value-based approval matrix on the opportunity value:
--       < 3L auto | 3L-5L vertical head | > 5L business head.
--   * opportunity_items: qty + unit price per item; the project target value
--     is the sum of line totals and is maintained automatically.
--   * quotations + quotation_items: snapshot created from current items.
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0009_opportunity_revamp.sql

-- New notification kind (own transaction; enum values must commit before use).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'notification_kind'::regtype AND enumlabel = 'approval') THEN
        ALTER TYPE notification_kind ADD VALUE 'approval';
    END IF;
END $$;

BEGIN;

ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS opportunity_number text,
    ADD COLUMN IF NOT EXISTS segment_id     uuid REFERENCES product_master(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS vertical_id    uuid REFERENCES product_master(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS salesperson_id uuid REFERENCES users(id)          ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS approval_status text NOT NULL DEFAULT 'auto'
        CHECK (approval_status IN ('auto', 'pending', 'approved', 'rejected')),
    ADD COLUMN IF NOT EXISTS approval_level  text
        CHECK (approval_level IS NULL OR approval_level IN ('vertical_head', 'business_head')),
    ADD COLUMN IF NOT EXISTS approver_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS approved_at     timestamptz,
    ADD COLUMN IF NOT EXISTS approval_note   text;
CREATE UNIQUE INDEX IF NOT EXISTS projects_opp_number_key
    ON projects (opportunity_number) WHERE opportunity_number IS NOT NULL;
CREATE INDEX IF NOT EXISTS projects_salesperson_idx ON projects(salesperson_id);

CREATE TABLE IF NOT EXISTS opportunity_items (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id  uuid NOT NULL REFERENCES projects(id)     ON DELETE CASCADE,
    item_id     uuid NOT NULL REFERENCES product_master(id) ON DELETE CASCADE,
    qty         numeric(12,2) NOT NULL CHECK (qty > 0),
    unit_price  numeric(14,2) NOT NULL CHECK (unit_price >= 0),
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (project_id, item_id)
);
CREATE INDEX IF NOT EXISTS opportunity_items_project_idx ON opportunity_items(project_id);

CREATE TABLE IF NOT EXISTS quotations (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id   uuid NOT NULL REFERENCES projects(id)     ON DELETE CASCADE,
    quote_number text NOT NULL,
    status       text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'accepted', 'rejected')),
    total        numeric(14,2) NOT NULL DEFAULT 0,
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, quote_number)
);
CREATE INDEX IF NOT EXISTS quotations_project_idx ON quotations(project_id);

CREATE TABLE IF NOT EXISTS quotation_items (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    quotation_id uuid NOT NULL REFERENCES quotations(id) ON DELETE CASCADE,
    item_id      uuid REFERENCES product_master(id) ON DELETE SET NULL,
    item_name    text NOT NULL,
    item_code    text,
    qty          numeric(12,2) NOT NULL,
    unit_price   numeric(14,2) NOT NULL,
    line_total   numeric(14,2) NOT NULL
);
CREATE INDEX IF NOT EXISTS quotation_items_quote_idx ON quotation_items(quotation_id);

COMMIT;
