-- seed_salesperson.sql — demo salesperson expected by regression.py
-- (admin@gmail.com, employee code 130, reports to Karthik Lead). Idempotent.
BEGIN;

INSERT INTO users (org_id, name, first_name, last_name, username, email, mobile, role, role_id, manager_id, employee_code, vehicle, password_hash)
SELECT o.id, 'admin user', 'Admin', 'User', 'sales130', 'admin@gmail.com', '9000000008', 'marketing_user',
       (SELECT id FROM roles WHERE base_role = 'marketing_user' LIMIT 1),
       (SELECT id FROM users WHERE email = 'karthik@saportal.local'),
       '130', 'two_wheeler',
       crypt(encode(digest('Demo@123', 'sha256'), 'hex'), gen_salt('bf'))
FROM (SELECT id FROM organizations WHERE parent_id IS NULL ORDER BY created_at LIMIT 1) o
WHERE NOT EXISTS (SELECT 1 FROM users WHERE email = 'admin@gmail.com');

COMMIT;
