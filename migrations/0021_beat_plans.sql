-- 0021_beat_plans.sql — Weekly beat plans: a field user's planned customer
-- visits for a Mon–Sun week. Items complete automatically when an approved
-- visit to the same customer happens on the planned day.

BEGIN;

CREATE TYPE beat_plan_status AS ENUM ('draft', 'submitted', 'approved', 'rejected');

CREATE TABLE beat_plans (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id       uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    week_start   date NOT NULL,               -- Monday of the week
    status       beat_plan_status NOT NULL DEFAULT 'draft',
    approved_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    approved_at  timestamptz,
    remarks      text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, week_start)
);

CREATE TABLE beat_plan_items (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    plan_id    uuid NOT NULL REFERENCES beat_plans(id) ON DELETE CASCADE,
    client_id  uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    day        date NOT NULL,
    note       text,
    seq        int NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX beat_plan_items_plan_idx ON beat_plan_items(plan_id);

ALTER TABLE beat_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE beat_plans FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON beat_plans
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

ALTER TABLE beat_plan_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE beat_plan_items FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON beat_plan_items
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

COMMIT;
