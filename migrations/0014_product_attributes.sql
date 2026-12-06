-- 0014: Flexible Product Master — free-form custom attributes on any node
-- (Segment / Vertical / Brand / Item). HR/admin attach whatever key-values
-- the business needs (HSN code, GST %, warranty, specs) without schema
-- changes; stored as JSONB and surfaced through the products API.

BEGIN;

ALTER TABLE product_master
    ADD COLUMN attributes jsonb NOT NULL DEFAULT '{}'::jsonb;

COMMIT;
