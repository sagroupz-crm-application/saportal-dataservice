-- 0071: Employee self-onboarding. HR feeds/creates the user account; the new
-- employee logs in and completes a configurable registration (personal,
-- education, experience, family/insurance, nominee) plus a configurable
-- document checklist. HR validates; the user's real role then activates.
-- Document size limit is configurable (org_settings key "onboarding",
-- max_file_mb) but never above 2 MB per file.

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS onboarding_status text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS onboarding_role text;

CREATE TABLE IF NOT EXISTS onboarding_submissions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES client_workspaces(id),
  org_id      uuid NOT NULL,
  user_id     uuid NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  sections    jsonb NOT NULL DEFAULT '{}'::jsonb,
  status      text NOT NULL DEFAULT 'submitted',
  review_comment text NOT NULL DEFAULT '',
  submitted_at timestamptz NOT NULL DEFAULT now(),
  reviewed_by uuid REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS onboarding_submissions_ws_status ON onboarding_submissions(workspace_id, status);

CREATE TABLE IF NOT EXISTS onboarding_documents (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES client_workspaces(id),
  org_id      uuid NOT NULL,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  doc_key     text NOT NULL,
  doc_label   text NOT NULL DEFAULT '',
  file_key    text NOT NULL,
  file_name   text NOT NULL DEFAULT '',
  file_size   bigint NOT NULL DEFAULT 0,
  content_type text NOT NULL DEFAULT 'application/octet-stream',
  uploaded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, doc_key)
);
CREATE INDEX IF NOT EXISTS onboarding_documents_user ON onboarding_documents(user_id);

-- Grant the "onboarding" menu to every role that already has a menus array.
UPDATE roles SET menus = menus || '["onboarding"]'::jsonb
WHERE menus IS NOT NULL AND NOT (menus @> '["onboarding"]'::jsonb);
