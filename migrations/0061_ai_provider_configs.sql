-- 0061_ai_provider_configs.sql
-- Workspace-owned Gemini drafting credentials. Secrets are AES-GCM encrypted
-- by the AI service; this table never contains a plaintext API key.
BEGIN;

CREATE TABLE IF NOT EXISTS ai_provider_configs (
    workspace_id       uuid PRIMARY KEY REFERENCES client_workspaces(id) ON DELETE CASCADE,
    provider           text NOT NULL DEFAULT 'google_gemini' CHECK (provider='google_gemini'),
    model              text NOT NULL DEFAULT 'gemini-2.5-flash',
    enabled            boolean NOT NULL DEFAULT false,
    secret_ciphertext  bytea,
    secret_nonce       bytea,
    created_by         uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by         uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now(),
    CHECK (char_length(model) BETWEEN 2 AND 100),
    CHECK (model ~ '^gemini-[a-z0-9.-]+$'),
    CHECK ((secret_ciphertext IS NULL AND secret_nonce IS NULL) OR
           (secret_ciphertext IS NOT NULL AND secret_nonce IS NOT NULL))
);

-- Enablement is validated by the AI service. A table-level enabled/ciphertext
-- constraint would reject key-preserving UPSERTs before COALESCE is evaluated.
ALTER TABLE ai_provider_configs DROP CONSTRAINT IF EXISTS ai_provider_configs_check1;

ALTER TABLE ai_provider_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_provider_configs FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON ai_provider_configs;
CREATE POLICY workspace_isolation ON ai_provider_configs
    USING (workspace_id=current_workspace_id())
    WITH CHECK (workspace_id=current_workspace_id());

COMMENT ON TABLE ai_provider_configs IS 'Workspace Gemini drafting settings. secret_ciphertext and secret_nonce contain AES-GCM protected credentials only; no plaintext keys or arbitrary provider URLs.';

COMMIT;
