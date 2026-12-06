-- 0068_user_dashboards.sql
-- Personalized, prompt-generated dashboards. Every user can create ad-hoc
-- ("use and forget") dashboards from the Overview > Customize tab or save them
-- for daily reuse. Config is a validated widget list (see analytics CRUD and
-- the ai dashboards/generate endpoint); soft delete via is_active.
BEGIN;

CREATE TABLE IF NOT EXISTS user_dashboards (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id      uuid NOT NULL,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (char_length(name) BETWEEN 2 AND 120),
    description text NOT NULL DEFAULT '',
    config      jsonb NOT NULL DEFAULT '{}'::jsonb,
    is_active   boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS user_dashboards_user_idx ON user_dashboards (user_id, is_active);
CREATE INDEX IF NOT EXISTS user_dashboards_org_idx ON user_dashboards (org_id, is_active);

COMMIT;

-- Grant the new Sales Dashboard screen to every role that can see the
-- Overview (dashboard) screen — it is the same data, just the full view.
UPDATE roles SET menus = menus || '"sales-dashboard"'::jsonb
WHERE NOT menus @> '"sales-dashboard"'::jsonb
  AND menus @> '"dashboard"'::jsonb;
