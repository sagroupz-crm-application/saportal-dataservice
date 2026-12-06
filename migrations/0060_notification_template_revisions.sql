-- 0060_notification_template_revisions.sql
-- Workspace-owned, immutable notification content revisions and recoverable lifecycle.
-- Existing notifications, provider configuration, deliveries and approval links are unchanged.
BEGIN;

CREATE TABLE IF NOT EXISTS notification_templates (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    channel      text NOT NULL CHECK (channel IN ('email','whatsapp')),
    kind         text NOT NULL,
    name         text NOT NULL,
    description  text NOT NULL DEFAULT '',
    subject      text NOT NULL DEFAULT '',
    body_text    text NOT NULL,
    accent_color text NOT NULL DEFAULT '#17212B',
    header_label text NOT NULL DEFAULT 'SA Portal',
    footer_note  text NOT NULL DEFAULT '',
    button_label text NOT NULL DEFAULT 'Open SA Portal',
    version      integer NOT NULL DEFAULT 1 CHECK (version > 0),
    is_default   boolean NOT NULL DEFAULT false,
    status       text NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive')),
    is_active    boolean NOT NULL DEFAULT true,
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    deleted_at   timestamptz,
    deleted_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    CHECK ((is_active AND deleted_at IS NULL) OR (NOT is_active AND deleted_at IS NOT NULL)),
    CHECK (NOT is_default OR (is_active AND status='active')),
    CHECK (char_length(name) BETWEEN 2 AND 120),
    CHECK (char_length(description) <= 500),
    CHECK (char_length(subject) <= 200),
    CHECK (char_length(body_text) BETWEEN 1 AND 10000),
    CHECK (accent_color ~ '^#[0-9A-Fa-f]{6}$'),
    CHECK (char_length(header_label) <= 120),
    CHECK (char_length(footer_note) <= 500),
    CHECK (char_length(button_label) <= 80)
);

CREATE UNIQUE INDEX IF NOT EXISTS notification_templates_active_name_idx
    ON notification_templates(workspace_id,channel,kind,lower(name)) WHERE is_active;
CREATE UNIQUE INDEX IF NOT EXISTS notification_templates_one_default_idx
    ON notification_templates(workspace_id,channel,kind) WHERE is_default AND is_active;
CREATE INDEX IF NOT EXISTS notification_templates_workspace_lifecycle_idx
    ON notification_templates(workspace_id,is_active,status,channel,kind,updated_at DESC);

CREATE TABLE IF NOT EXISTS notification_template_versions (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    template_id  uuid NOT NULL REFERENCES notification_templates(id) ON DELETE RESTRICT,
    version      integer NOT NULL CHECK (version > 0),
    name         text NOT NULL,
    description  text NOT NULL DEFAULT '',
    subject      text NOT NULL DEFAULT '',
    body_text    text NOT NULL,
    accent_color text NOT NULL,
    header_label text NOT NULL,
    footer_note  text NOT NULL DEFAULT '',
    button_label text NOT NULL,
    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE(template_id,version)
);
CREATE INDEX IF NOT EXISTS notification_template_versions_template_idx
    ON notification_template_versions(template_id,version DESC);
CREATE INDEX IF NOT EXISTS notification_template_versions_workspace_idx
    ON notification_template_versions(workspace_id,template_id,version DESC);

ALTER TABLE notification_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_templates FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON notification_templates;
CREATE POLICY workspace_isolation ON notification_templates
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

ALTER TABLE notification_template_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_template_versions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON notification_template_versions;
CREATE POLICY workspace_isolation ON notification_template_versions
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

COMMENT ON TABLE notification_templates IS 'Workspace notification content. is_active=false means soft deleted; status controls availability independently.';
COMMENT ON TABLE notification_template_versions IS 'Immutable notification content revisions. Lifecycle changes never create content revisions.';

COMMIT;
