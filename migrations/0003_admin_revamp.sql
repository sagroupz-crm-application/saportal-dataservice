-- 0003_admin_revamp.sql — dynamic roles with menu mapping, stage master,
-- richer user profile fields, global email/username uniqueness, and a
-- stage pointer on projects (opportunities).
-- Safe to run once on a database that already has 0001 + 0002 applied.

BEGIN;

-- ── Dynamic roles ──────────────────────────────────────────────────────────
-- A role maps a display name to a set of menu keys (jsonb array) plus a
-- base_role enum used by backend authorization checks. Menu visibility in
-- the web/mobile UI is driven entirely by `menus`.
CREATE TABLE IF NOT EXISTS roles (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL UNIQUE,
    description text,
    base_role   user_role NOT NULL DEFAULT 'marketing_user',
    menus       jsonb NOT NULL DEFAULT '[]'::jsonb,
    is_system   boolean NOT NULL DEFAULT false,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- ── Stage master ───────────────────────────────────────────────────────────
-- Pipeline stages are user-definable: name, completion %, order and outcome.
-- outcome: open (in pipeline) | won (closed 100%) | lost (rejected 100%).
CREATE TABLE IF NOT EXISTS stage_master (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name       text NOT NULL UNIQUE,
    percentage numeric(5,2) NOT NULL CHECK (percentage BETWEEN 0 AND 100),
    sort_order int NOT NULL DEFAULT 0,
    outcome    text NOT NULL DEFAULT 'open' CHECK (outcome IN ('open','won','lost')),
    is_active  boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- ── User profile fields ────────────────────────────────────────────────────
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS first_name text,
    ADD COLUMN IF NOT EXISTS last_name  text,
    ADD COLUMN IF NOT EXISTS username   citext,
    ADD COLUMN IF NOT EXISTS mobile     text,
    ADD COLUMN IF NOT EXISTS role_id    uuid REFERENCES roles(id) ON DELETE SET NULL;

-- Backfill first_name from the legacy display name.
UPDATE users SET first_name = name WHERE first_name IS NULL;

-- Email and username are globally unique (no longer per-organization).
DROP INDEX IF EXISTS users_org_email_key;
CREATE UNIQUE INDEX IF NOT EXISTS users_email_key    ON users (lower(email::text)) WHERE email IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS users_username_key ON users (lower(username::text)) WHERE username IS NOT NULL;

-- ── Opportunities: current stage from the stage master ─────────────────────
ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS stage_id uuid REFERENCES stage_master(id) ON DELETE SET NULL;

-- ── Seed: default roles mirroring the legacy enum ──────────────────────────
INSERT INTO roles (name, description, base_role, menus, is_system) VALUES
('Super Admin', 'Full access to every module', 'super_admin',
 '["dashboard","attendance","visits","timesheets","clients","opportunities","targets","trips","claims","rates","organizations","users","roles","stages","reports","notifications"]', true),
('HR Admin', 'People, organization and access administration', 'hr_admin',
 '["dashboard","attendance","visits","timesheets","trips","claims","rates","organizations","users","roles","stages","reports","notifications"]', true),
('Manager', 'Team oversight and approvals', 'manager',
 '["dashboard","attendance","visits","timesheets","clients","opportunities","targets","trips","claims","reports","notifications"]', true),
('Lead', 'Field team lead', 'lead',
 '["dashboard","attendance","visits","timesheets","clients","opportunities","targets","trips","claims","reports","notifications"]', true),
('Marketing User', 'Field sales user', 'marketing_user',
 '["dashboard","attendance","visits","timesheets","opportunities","targets","trips","claims","reports","notifications"]', true)
ON CONFLICT (name) DO NOTHING;

-- Link existing users to the role row matching their enum role.
UPDATE users u SET role_id = r.id
FROM roles r
WHERE u.role_id IS NULL AND r.base_role = u.role;

-- ── Seed: default pipeline stages ──────────────────────────────────────────
INSERT INTO stage_master (name, percentage, sort_order, outcome) VALUES
('Created',       5,   1, 'open'),
('Client Visit',  10,  2, 'open'),
('Qualified',     20,  3, 'open'),
('Proposal Sent', 40,  4, 'open'),
('Negotiation',   60,  5, 'open'),
('Closed',        100, 6, 'won'),
('Rejected',      100, 7, 'lost')
ON CONFLICT (name) DO NOTHING;

COMMIT;
