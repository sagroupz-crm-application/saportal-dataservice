-- 0033_client_runtime_fixes.sql
-- Align persisted custom-field types with the client-configurable runtime.
BEGIN;

ALTER TABLE field_definitions DROP CONSTRAINT IF EXISTS field_definitions_field_type_check;
ALTER TABLE field_definitions ADD CONSTRAINT field_definitions_field_type_check
    CHECK (field_type IN ('text','textarea','number','date','time','datetime','select','boolean','url','user'));

COMMIT;
