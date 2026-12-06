-- 0053_notification_providers.sql — workspace-owned SendGrid/Karix delivery,
-- retryable delivery evidence, and secure remote approval actions.
-- Additive only: existing notifications and business records are not changed.

BEGIN;

CREATE TABLE IF NOT EXISTS notification_provider_configs (
    workspace_id       uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    channel            text NOT NULL CHECK (channel IN ('email','whatsapp')),
    provider           text NOT NULL CHECK (provider IN ('sendgrid','karix')),
    enabled            boolean NOT NULL DEFAULT false,
    public_config      jsonb NOT NULL DEFAULT '{}'::jsonb,
    secret_ciphertext  bytea,
    secret_nonce       bytea,
    created_by         uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by         uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, channel),
    CHECK ((channel='email' AND provider='sendgrid') OR (channel='whatsapp' AND provider='karix')),
    CHECK (jsonb_typeof(public_config)='object')
);

CREATE TABLE IF NOT EXISTS notification_deliveries (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id     uuid REFERENCES notifications(id) ON DELETE CASCADE,
    workspace_id        uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id              uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id             uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    channel             text NOT NULL CHECK (channel IN ('email','whatsapp')),
    provider            text NOT NULL CHECK (provider IN ('sendgrid','karix')),
    destination         text,
    status              text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','sent','failed','skipped')),
    attempts            integer NOT NULL DEFAULT 0 CHECK (attempts>=0),
    provider_message_id text,
    last_error          text,
    next_attempt_at     timestamptz NOT NULL DEFAULT now(),
    sent_at             timestamptz,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now(),
    UNIQUE (notification_id, channel)
);
CREATE INDEX IF NOT EXISTS notification_deliveries_due_idx
    ON notification_deliveries(status,next_attempt_at,created_at);
CREATE INDEX IF NOT EXISTS notification_deliveries_workspace_idx
    ON notification_deliveries(workspace_id,created_at DESC);

CREATE TABLE IF NOT EXISTS notification_action_tokens (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id uuid NOT NULL UNIQUE REFERENCES notifications(id) ON DELETE CASCADE,
    workspace_id    uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    org_id          uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    callback_url    text NOT NULL,
    callback_kind   text NOT NULL,
    expires_at      timestamptz NOT NULL,
    processing_at   timestamptz,
    used_at         timestamptz,
    decision        text CHECK (decision IN ('approve','reject')),
    channel         text CHECK (channel IN ('email','whatsapp')),
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS notification_action_tokens_user_idx
    ON notification_action_tokens(user_id,expires_at);

COMMENT ON TABLE notification_provider_configs IS 'Provider secrets are AES-GCM encrypted by the notification service; public_config never contains credentials.';
COMMENT ON TABLE notification_action_tokens IS 'Remote actions require an HMAC-signed URL, explicit POST confirmation, expiry and single-use locking. Business APIs remain authoritative.';

COMMIT;
