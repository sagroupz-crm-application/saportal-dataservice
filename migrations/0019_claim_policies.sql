-- 0019_claim_policies.sql — Expense claim policy engine + payment tracking.
-- Policies cap spend per expense type over a period; enforcement happens at
-- claim submission time. Masters live at the company root org (shared catalog).

BEGIN;

CREATE TYPE policy_period AS ENUM ('daily', 'monthly', 'per_claim');

CREATE TABLE claim_policies (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    expense_type expense_type NOT NULL,
    period       policy_period NOT NULL DEFAULT 'monthly',
    limit_amount numeric(12,2) NOT NULL CHECK (limit_amount > 0),
    hard_block   boolean NOT NULL DEFAULT false, -- true: reject; false: warn
    is_active    boolean NOT NULL DEFAULT true,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, expense_type, period)
);

ALTER TABLE claim_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE claim_policies FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON claim_policies
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

-- Payment lifecycle for finance: unpaid → processing → paid.
ALTER TABLE claims ADD COLUMN payment_status text NOT NULL DEFAULT 'unpaid'
    CHECK (payment_status IN ('unpaid', 'processing', 'paid'));
ALTER TABLE claims ADD COLUMN paid_by uuid REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE claims ADD COLUMN paid_at timestamptz;

-- Sensible defaults for the demo company (root orgs only).
INSERT INTO claim_policies (org_id, expense_type, period, limit_amount, hard_block)
SELECT o.id, v.t::expense_type, v.p::policy_period, v.lim, v.hard
FROM (SELECT id FROM organizations WHERE parent_id IS NULL) o
CROSS JOIN (VALUES
    ('meal',   'daily',    500,  false),
    ('food',   'daily',    750,  false),
    ('hotel',  'daily',   3000,  true),
    ('flight', 'monthly', 15000, false),
    ('train',  'monthly',  5000,  false),
    ('bus',    'monthly',  2000,  false),
    ('parking','monthly', 1000,  false),
    ('toll',   'monthly',  2000,  false)
) AS v(t, p, lim, hard);

COMMIT;
