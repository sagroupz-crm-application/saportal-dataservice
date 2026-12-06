-- 0051_audit_security.sql — source IP evidence for administration and business audits.
-- Existing rows remain valid with NULL; new request-scoped writes capture a validated IP.
-- Rollback: DROP INDEX IF EXISTS audit_logs_ip_idx; ALTER TABLE audit_logs DROP COLUMN IF EXISTS ip_address;

BEGIN;

ALTER TABLE audit_logs ADD COLUMN IF NOT EXISTS ip_address inet;
CREATE INDEX IF NOT EXISTS audit_logs_ip_idx ON audit_logs(ip_address);
COMMENT ON COLUMN audit_logs.ip_address IS 'Validated direct client IP, or the gateway-supplied client IP when the direct peer is a trusted proxy.';

COMMIT;
