-- 0029: relax projects.approval_level check for extended approval chains + AI query logs
BEGIN;

-- 1) allow 'extended' so multi-step workflow rules can chain approvals
ALTER TABLE projects DROP CONSTRAINT IF EXISTS projects_approval_level_check;
ALTER TABLE projects ADD CONSTRAINT projects_approval_level_check
  CHECK (approval_level IS NULL OR (approval_level = ANY (ARRAY['vertical_head'::text, 'business_head'::text, 'extended'::text])));

-- 2) AI query audit trail (doc §M: every AI query is logged)
CREATE TABLE IF NOT EXISTS ai_query_logs (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id      uuid REFERENCES organizations(id) ON DELETE SET NULL,
  user_id     uuid REFERENCES users(id) ON DELETE SET NULL,
  question    text NOT NULL,
  intent      text,
  created_at  timestamp with time zone NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ai_query_logs_user_idx ON ai_query_logs(user_id);
CREATE INDEX IF NOT EXISTS ai_query_logs_created_idx ON ai_query_logs(created_at);

COMMIT;
