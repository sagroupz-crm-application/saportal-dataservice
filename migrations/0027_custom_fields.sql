-- 0027_custom_fields.sql — enterprise custom-fields engine (doc §5
-- "Dynamic schema"): field definitions per org/entity, values stored in a
-- custom_fields JSONB column on each entity table. Core columns stay
-- relational; clients extend entities without migrations.
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0027_custom_fields.sql

BEGIN;

CREATE TABLE IF NOT EXISTS field_definitions (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    entity     text NOT NULL CHECK (entity IN ('opportunity','user','claim','visit')),
    name       text NOT NULL,               -- snake_case storage key
    label      text NOT NULL,               -- display label
    field_type text NOT NULL DEFAULT 'text'
               CHECK (field_type IN ('text','number','date','select','boolean','url')),
    options    jsonb NOT NULL DEFAULT '[]', -- select choices
    required   boolean NOT NULL DEFAULT false,
    sort_order int NOT NULL DEFAULT 0,
    is_active  boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, entity, name)
);
CREATE INDEX IF NOT EXISTS field_defs_org_entity ON field_definitions (org_id, entity);

ALTER TABLE projects ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}';
ALTER TABLE users     ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}';
ALTER TABLE claims    ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}';
ALTER TABLE visits    ADD COLUMN IF NOT EXISTS custom_fields jsonb NOT NULL DEFAULT '{}';

COMMIT;
