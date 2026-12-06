-- Administration Part B4: configurable opportunity stage policies.
-- Existing rows and project stage references are preserved.
BEGIN;

ALTER TABLE stage_master DROP CONSTRAINT IF EXISTS stage_master_outcome_check;
ALTER TABLE stage_master ADD CONSTRAINT stage_master_outcome_check
    CHECK (outcome IN ('open','won','lost','on_hold','cancelled')) NOT VALID;
ALTER TABLE stage_master VALIDATE CONSTRAINT stage_master_outcome_check;

ALTER TABLE stage_master
    ADD COLUMN IF NOT EXISTS colour text NOT NULL DEFAULT '#2563eb',
    ADD COLUMN IF NOT EXISTS is_terminal boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS required_fields jsonb NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS allowed_roles jsonb NOT NULL DEFAULT '[]'::jsonb;

UPDATE stage_master SET is_terminal = outcome IN ('won','lost','cancelled')
WHERE outcome IN ('won','lost','cancelled') AND is_terminal = false;

ALTER TABLE stage_master DROP CONSTRAINT IF EXISTS stage_master_colour_check;
ALTER TABLE stage_master ADD CONSTRAINT stage_master_colour_check
    CHECK (colour ~ '^#[0-9A-Fa-f]{6}$') NOT VALID;
ALTER TABLE stage_master VALIDATE CONSTRAINT stage_master_colour_check;
ALTER TABLE stage_master DROP CONSTRAINT IF EXISTS stage_master_required_fields_check;
ALTER TABLE stage_master ADD CONSTRAINT stage_master_required_fields_check
    CHECK (jsonb_typeof(required_fields) = 'array' AND jsonb_array_length(required_fields) <= 50) NOT VALID;
ALTER TABLE stage_master VALIDATE CONSTRAINT stage_master_required_fields_check;
ALTER TABLE stage_master DROP CONSTRAINT IF EXISTS stage_master_allowed_roles_check;
ALTER TABLE stage_master ADD CONSTRAINT stage_master_allowed_roles_check
    CHECK (jsonb_typeof(allowed_roles) = 'array' AND jsonb_array_length(allowed_roles) <= 50) NOT VALID;
ALTER TABLE stage_master VALIDATE CONSTRAINT stage_master_allowed_roles_check;

COMMIT;
