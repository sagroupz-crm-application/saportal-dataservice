-- 0064_customer_locations_live_visits.sql
-- Multiple customer destinations and immutable visit destination snapshots.
-- Additive and rerun-safe. Existing client/project visits remain supported.
BEGIN;

CREATE TABLE IF NOT EXISTS customer_locations (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_org_id   uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    workspace_id      uuid NOT NULL REFERENCES client_workspaces(id) ON DELETE CASCADE,
    name              text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 200),
    location_type     text NOT NULL DEFAULT 'office' CHECK (location_type IN ('office','branch','site','other')),
    address           text NOT NULL DEFAULT '',
    lat               double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lng               double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
    geofence_radius_m double precision NOT NULL DEFAULT 200 CHECK (geofence_radius_m BETWEEN 10 AND 100000),
    contact_person    text,
    contact_phone     text,
    is_primary        boolean NOT NULL DEFAULT false,
    is_active         boolean NOT NULL DEFAULT true,
    created_by        uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS customer_locations_customer_idx
    ON customer_locations(customer_org_id, is_active, is_primary DESC, name);
CREATE INDEX IF NOT EXISTS customer_locations_workspace_idx
    ON customer_locations(workspace_id, is_active);
CREATE UNIQUE INDEX IF NOT EXISTS customer_locations_one_primary_idx
    ON customer_locations(customer_org_id) WHERE is_primary;

-- Import only trustworthy existing coordinates. Address-only customers are
-- deliberately left empty so a user can pin the real destination on the map.
INSERT INTO customer_locations (
    customer_org_id, workspace_id, name, location_type, address, lat, lng,
    geofence_radius_m, is_primary, is_active
)
SELECT o.id, o.workspace_id, 'Primary office', 'office',
       COALESCE(o.settings->>'address', ''),
       (o.settings->>'office_lat')::double precision,
       (o.settings->>'office_lng')::double precision,
       CASE
         WHEN COALESCE(o.settings->>'geofence_radius_m', '') ~ '^[0-9]+([.][0-9]+)?$'
         THEN CASE
           WHEN (o.settings->>'geofence_radius_m')::double precision BETWEEN 10 AND 100000
           THEN (o.settings->>'geofence_radius_m')::double precision ELSE 200 END
         ELSE 200
       END,
       o.status = 'active', o.status = 'active'
FROM organizations o
WHERE o.kind = 'customer'
  AND COALESCE(o.settings->>'office_lat', '') ~ '^-?[0-9]+([.][0-9]+)?$'
  AND COALESCE(o.settings->>'office_lng', '') ~ '^-?[0-9]+([.][0-9]+)?$'
  AND (o.settings->>'office_lat')::double precision BETWEEN -90 AND 90
  AND (o.settings->>'office_lng')::double precision BETWEEN -180 AND 180
  AND NOT ((o.settings->>'office_lat')::double precision = 0 AND (o.settings->>'office_lng')::double precision = 0)
  AND NOT EXISTS (SELECT 1 FROM customer_locations cl WHERE cl.customer_org_id = o.id);

INSERT INTO customer_locations (
    customer_org_id, workspace_id, name, location_type, address, lat, lng,
    contact_person, contact_phone, is_primary, is_active, created_by
)
SELECT src.customer_org_id, src.workspace_id, 'Primary office', 'office',
       src.address, src.lat, src.lng, src.contact_person, src.phone,
       src.is_active, src.is_active, src.created_by
FROM (
    SELECT DISTINCT ON (o.id)
           o.id AS customer_org_id, o.workspace_id,
           COALESCE(c.address, '') AS address, c.lat, c.lng,
           c.contact_person, c.phone, c.created_by, o.status = 'active' AS is_active
    FROM organizations o
    JOIN organizations legacy_org ON legacy_org.workspace_id = o.workspace_id
    JOIN clients c ON c.org_id = legacy_org.id AND lower(trim(c.name)) = lower(trim(o.name))
    WHERE o.kind = 'customer'
      AND c.lat BETWEEN -90 AND 90 AND c.lng BETWEEN -180 AND 180
      AND NOT (c.lat = 0 AND c.lng = 0)
    ORDER BY o.id, c.created_at, c.id
) src
WHERE NOT EXISTS (SELECT 1 FROM customer_locations cl WHERE cl.customer_org_id = src.customer_org_id);

ALTER TABLE visits ADD COLUMN IF NOT EXISTS customer_org_id uuid REFERENCES organizations(id) ON DELETE SET NULL;
ALTER TABLE visits ADD COLUMN IF NOT EXISTS customer_location_id uuid REFERENCES customer_locations(id) ON DELETE SET NULL;
ALTER TABLE visits ADD COLUMN IF NOT EXISTS destination_name text;
ALTER TABLE visits ADD COLUMN IF NOT EXISTS destination_address text;
ALTER TABLE visits ADD COLUMN IF NOT EXISTS destination_lat double precision;
ALTER TABLE visits ADD COLUMN IF NOT EXISTS destination_lng double precision;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'visits_customer_location_coordinates_check') THEN
        ALTER TABLE visits ADD CONSTRAINT visits_customer_location_coordinates_check CHECK (
            (destination_lat IS NULL AND destination_lng IS NULL) OR
            (destination_lat BETWEEN -90 AND 90 AND destination_lng BETWEEN -180 AND 180)
        );
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS visits_customer_location_idx
    ON visits(customer_org_id, customer_location_id, created_at DESC)
    WHERE customer_location_id IS NOT NULL;

ALTER TABLE customer_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE customer_locations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS workspace_isolation ON customer_locations;
CREATE POLICY workspace_isolation ON customer_locations
    USING (workspace_id = current_workspace_id())
    WITH CHECK (workspace_id = current_workspace_id());

COMMIT;
