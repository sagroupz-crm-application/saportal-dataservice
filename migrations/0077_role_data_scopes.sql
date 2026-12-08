-- 0077: configurable, per-role row-level data scopes.
-- data_scopes maps a feature key to 'self' | 'team' | 'all'. Missing keys fall
-- back to the built-in default for the role's base type, so existing behavior
-- is preserved until an admin configures a scope explicitly.
ALTER TABLE roles ADD COLUMN IF NOT EXISTS data_scopes jsonb NOT NULL DEFAULT '{}'::jsonb;
