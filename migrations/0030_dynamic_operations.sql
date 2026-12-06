-- 0030_dynamic_operations.sql
-- Dynamic modules and records, audited automation, field orders/payments,
-- and skill-aware service dispatch. Existing records are not modified.
BEGIN;

CREATE TABLE IF NOT EXISTS custom_modules (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    slug           text NOT NULL CHECK (slug ~ '^[a-z][a-z0-9_]{1,62}$'),
    singular_label text NOT NULL,
    plural_label   text NOT NULL,
    icon           text NOT NULL DEFAULT 'layers',
    description    text NOT NULL DEFAULT '',
    fields         jsonb NOT NULL DEFAULT '[]',
    is_active      boolean NOT NULL DEFAULT true,
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, slug)
);

CREATE TABLE IF NOT EXISTS custom_records (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    module_id      uuid NOT NULL REFERENCES custom_modules(id) ON DELETE CASCADE,
    owner_id       uuid REFERENCES users(id) ON DELETE SET NULL,
    status         text NOT NULL DEFAULT 'active',
    data           jsonb NOT NULL DEFAULT '{}',
    idempotency_key text,
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    updated_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS custom_records_module_idx ON custom_records(module_id, created_at DESC);
CREATE INDEX IF NOT EXISTS custom_records_owner_idx ON custom_records(owner_id, status);
CREATE INDEX IF NOT EXISTS custom_records_data_idx ON custom_records USING gin(data);

CREATE TABLE IF NOT EXISTS automation_rules (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    module_id      uuid NOT NULL REFERENCES custom_modules(id) ON DELETE CASCADE,
    name           text NOT NULL,
    event          text NOT NULL CHECK (event IN ('create','update')),
    condition_field text NOT NULL DEFAULT '',
    condition_operator text NOT NULL DEFAULT 'always'
        CHECK (condition_operator IN ('always','eq','neq','gt','gte','lt','lte','contains')),
    condition_value text NOT NULL DEFAULT '',
    action         text NOT NULL CHECK (action IN ('set_status','notify_owner')),
    action_value   text NOT NULL DEFAULT '',
    priority       integer NOT NULL DEFAULT 100,
    is_active      boolean NOT NULL DEFAULT true,
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS automation_rules_module_idx ON automation_rules(module_id, event, priority);

CREATE TABLE IF NOT EXISTS automation_logs (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    rule_id        uuid REFERENCES automation_rules(id) ON DELETE SET NULL,
    record_id      uuid REFERENCES custom_records(id) ON DELETE CASCADE,
    event          text NOT NULL,
    result         text NOT NULL,
    message        text NOT NULL DEFAULT '',
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS automation_logs_record_idx ON automation_logs(record_id, created_at DESC);
CREATE INDEX IF NOT EXISTS automation_logs_org_idx ON automation_logs(org_id, created_at DESC);

CREATE TABLE IF NOT EXISTS sales_orders (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    order_number   text NOT NULL,
    customer_org_id uuid REFERENCES organizations(id) ON DELETE SET NULL,
    project_id     uuid REFERENCES projects(id) ON DELETE SET NULL,
    owner_id       uuid REFERENCES users(id) ON DELETE SET NULL,
    status         text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft','confirmed','dispatched','completed','cancelled')),
    subtotal       numeric(14,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
    discount       numeric(14,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
    tax            numeric(14,2) NOT NULL DEFAULT 0 CHECK (tax >= 0),
    total          numeric(14,2) NOT NULL DEFAULT 0 CHECK (total >= 0),
    paid_amount    numeric(14,2) NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
    payment_status text NOT NULL DEFAULT 'unpaid'
        CHECK (payment_status IN ('unpaid','partially_paid','paid')),
    notes          text NOT NULL DEFAULT '',
    idempotency_key text,
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, order_number),
    UNIQUE (org_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS sales_orders_owner_idx ON sales_orders(owner_id, created_at DESC);
CREATE INDEX IF NOT EXISTS sales_orders_customer_idx ON sales_orders(customer_org_id, status);

CREATE TABLE IF NOT EXISTS sales_order_items (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    order_id       uuid NOT NULL REFERENCES sales_orders(id) ON DELETE CASCADE,
    product_id     uuid REFERENCES product_master(id) ON DELETE SET NULL,
    item_name      text NOT NULL,
    item_code      text NOT NULL DEFAULT '',
    quantity       numeric(12,3) NOT NULL CHECK (quantity > 0),
    unit_price     numeric(14,2) NOT NULL CHECK (unit_price >= 0),
    line_total     numeric(14,2) NOT NULL CHECK (line_total >= 0),
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sales_order_items_order_idx ON sales_order_items(order_id);

CREATE TABLE IF NOT EXISTS payments (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    order_id       uuid NOT NULL REFERENCES sales_orders(id) ON DELETE CASCADE,
    amount         numeric(14,2) NOT NULL CHECK (amount > 0),
    method         text NOT NULL CHECK (method IN ('cash','bank_transfer','upi','card','cheque','other')),
    reference      text NOT NULL DEFAULT '',
    collected_by   uuid REFERENCES users(id) ON DELETE SET NULL,
    collected_at   timestamptz NOT NULL DEFAULT now(),
    idempotency_key text,
    notes          text NOT NULL DEFAULT '',
    UNIQUE (org_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS payments_order_idx ON payments(order_id, collected_at DESC);

CREATE TABLE IF NOT EXISTS service_orders (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    service_number text NOT NULL,
    customer_org_id uuid REFERENCES organizations(id) ON DELETE SET NULL,
    project_id     uuid REFERENCES projects(id) ON DELETE SET NULL,
    title          text NOT NULL,
    description    text NOT NULL DEFAULT '',
    priority       text NOT NULL DEFAULT 'normal'
        CHECK (priority IN ('low','normal','high','urgent')),
    status         text NOT NULL DEFAULT 'unassigned'
        CHECK (status IN ('unassigned','scheduled','in_progress','on_hold','completed','cancelled')),
    required_skills jsonb NOT NULL DEFAULT '[]',
    scheduled_start timestamptz,
    scheduled_end   timestamptz,
    assignee_id    uuid REFERENCES users(id) ON DELETE SET NULL,
    location_text  text NOT NULL DEFAULT '',
    latitude       double precision,
    longitude      double precision,
    resolution     text NOT NULL DEFAULT '',
    created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, service_number),
    CHECK (scheduled_end IS NULL OR scheduled_start IS NULL OR scheduled_end > scheduled_start),
    CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
    CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
CREATE INDEX IF NOT EXISTS service_orders_assignee_idx ON service_orders(assignee_id, scheduled_start);
CREATE INDEX IF NOT EXISTS service_orders_status_idx ON service_orders(org_id, status, priority);

CREATE TABLE IF NOT EXISTS user_skills (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id         uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    user_id        uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    skill          text NOT NULL,
    proficiency    integer NOT NULL DEFAULT 1 CHECK (proficiency BETWEEN 1 AND 5),
    created_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, skill)
);
CREATE INDEX IF NOT EXISTS user_skills_skill_idx ON user_skills(org_id, lower(skill));

-- The same organization boundary used by the existing portal tables. The
-- dataservice sets app.org_id for transactions; direct reads also carry an
-- explicit org predicate in every handler query.
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['custom_modules','custom_records','automation_rules','automation_logs',
        'sales_orders','sales_order_items','payments','service_orders','user_skills'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
        EXECUTE format('CREATE POLICY org_isolation ON %I USING (org_in_subtree(org_id, (current_setting(''app.org_id'', true))::uuid))', t);
    END LOOP;
END $$;

-- Add grants only where missing; preserve every existing role/menu mapping.
UPDATE roles
SET menus = COALESCE(menus, '[]'::jsonb) || jsonb_build_array('orders')
WHERE base_role IN ('super_admin','hr_admin','md','manager','lead','marketing_user','employee')
  AND NOT COALESCE(menus, '[]'::jsonb) ? 'orders';
UPDATE roles
SET menus = COALESCE(menus, '[]'::jsonb) || jsonb_build_array('service-orders')
WHERE base_role IN ('super_admin','hr_admin','md','manager','lead','marketing_user','employee')
  AND NOT COALESCE(menus, '[]'::jsonb) ? 'service-orders';
UPDATE roles
SET menus = COALESCE(menus, '[]'::jsonb) || jsonb_build_array('modules')
WHERE base_role IN ('super_admin','hr_admin')
  AND NOT COALESCE(menus, '[]'::jsonb) ? 'modules';

COMMIT;
