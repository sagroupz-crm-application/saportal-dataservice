-- 0006_rehash_demo_passwords.sql
-- The web UI now hashes passwords with SHA-256 before sending, and login
-- verifies bcrypt(stored, sha256(password)). Existing accounts whose hashes
-- were stored as bcrypt(plain password) must be rehashed once, or their
-- users cannot log in from the web UI.
--
-- Covered here: the seeded super admin and the demo seed users.
-- Any OTHER user created before this change needs a password reset:
-- edit the user (or have them use a newly generated temporary password).
--
-- Run:
--   "C:\Program Files\PostgreSQL\18\bin\psql.exe" "postgres://postgres:admin@localhost:5432/saportal?sslmode=disable" -f 0006_rehash_demo_passwords.sql

BEGIN;

-- Super admin (password stays: ChangeMe123!)
UPDATE users
SET password_hash = crypt(encode(digest('ChangeMe123!', 'sha256'), 'hex'), gen_salt('bf'))
WHERE email = 'admin@saportal.local';

-- Demo users (password stays: Demo@123)
UPDATE users
SET password_hash = crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))
WHERE username IN ('suresh', 'latha', 'karthik', 'anitha', 'bala', 'chandru', 'divya');

COMMIT;
