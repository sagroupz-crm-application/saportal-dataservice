-- 0004_sales_revamp.sql — opportunities reference the organization master as
-- the customer, gain tentative close date / lead source, plus dynamic
-- contacts, documents, and lead-approved stage changes.
-- Safe to run once on a database that has 0001–0003 applied.

BEGIN;

-- ── Opportunity fields ─────────────────────────────────────────────────────
ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS customer_org_id     uuid REFERENCES organizations(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS tentative_close_date date,
    ADD COLUMN IF NOT EXISTS lead_source_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
    ALTER COLUMN client_id DROP NOT NULL;

-- Backfill lead source with the creator for existing rows.
UPDATE projects SET lead_source_user_id = created_by WHERE lead_source_user_id IS NULL;

-- ── Opportunity contacts (dynamic, many per opportunity) ───────────────────
CREATE TABLE IF NOT EXISTS opportunity_contacts (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    name       text NOT NULL,
    email      text,
    mobile     text,
    role       text,   -- decision maker, influencer, …
    dept       text,
    created_by uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS opp_contacts_project ON opportunity_contacts (project_id);

-- ── Opportunity documents (dynamic labels: id card, visiting card, invoice,
--    quotation, purchase order, …) ──────────────────────────────────────────
CREATE TABLE IF NOT EXISTS opportunity_documents (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id  uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    filename    text NOT NULL,
    label       text NOT NULL DEFAULT 'other',
    remark      text,
    blob_key    text NOT NULL,
    size_bytes  bigint,
    uploaded_by uuid REFERENCES users(id) ON DELETE SET NULL,
    uploaded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS opp_docs_project ON opportunity_documents (project_id);

-- ── Stage change requests (salesperson proposes, lead approves) ────────────
CREATE TABLE IF NOT EXISTS stage_change_requests (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id        uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    project_id    uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    requested_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    from_stage_id uuid REFERENCES stage_master(id) ON DELETE SET NULL,
    to_stage_id   uuid REFERENCES stage_master(id) ON DELETE SET NULL,
    remark        text,
    status        text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
    decided_by    uuid REFERENCES users(id) ON DELETE SET NULL,
    decided_at    timestamptz,
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS stage_req_project ON stage_change_requests (project_id);
CREATE INDEX IF NOT EXISTS stage_req_pending ON stage_change_requests (org_id) WHERE status = 'pending';

COMMIT;
