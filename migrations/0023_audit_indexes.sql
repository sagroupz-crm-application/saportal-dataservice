-- 0023_audit_indexes.sql — lookup indexes for the audit trail (table and
-- RLS policy already exist from the base schema).

BEGIN;

CREATE INDEX IF NOT EXISTS audit_logs_entity_idx ON audit_logs(entity, entity_id);
CREATE INDEX IF NOT EXISTS audit_logs_at_idx ON audit_logs(at DESC);
CREATE INDEX IF NOT EXISTS audit_logs_actor_idx ON audit_logs(actor_id);

COMMIT;
