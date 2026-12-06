-- 0025_org_settings.sql — per-organization dynamic configuration. Every
-- business rule that used to be hardcoded (approval value bands, SLA window,
-- enum labels) lives here now; services fall back to built-in defaults when
-- a key is absent, so the table can stay sparse.

BEGIN;

CREATE TABLE org_settings (
    org_id     uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
    key        text NOT NULL,
    value      jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    updated_by uuid REFERENCES users(id) ON DELETE SET NULL,
    PRIMARY KEY (org_id, key)
);

ALTER TABLE org_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE org_settings FORCE ROW LEVEL SECURITY;
CREATE POLICY org_isolation ON org_settings
    USING (org_in_subtree(org_id, (current_setting('app.org_id', true))::uuid));

-- Seed defaults for every existing organization.
INSERT INTO org_settings (org_id, key, value)
SELECT o.id, k.key, k.value
FROM organizations o
CROSS JOIN (VALUES
    ('approval_matrix', '[
        {"max_amount": 300000, "level": "auto",          "label": "Auto approve"},
        {"max_amount": 500000, "level": "vertical_head", "label": "Vertical head"},
        {"max_amount": null,   "level": "business_head", "label": "Business head"}
     ]'::jsonb),
    ('sla_window_hours', '48'::jsonb),
    ('attendance_modes', '[
        {"key": "office",      "label": "Office",      "needs_approval": false},
        {"key": "wfh",         "label": "Work from home", "needs_approval": true},
        {"key": "site_visit",  "label": "Site visit",  "needs_approval": true},
        {"key": "od",          "label": "On duty (OD)","needs_approval": true}
     ]'::jsonb),
    ('visit_modes', '[
        {"key": "direct",   "label": "Direct visit"},
        {"key": "in_house", "label": "In house"},
        {"key": "call",     "label": "Call"},
        {"key": "mail",     "label": "Mail"}
     ]'::jsonb),
    ('vehicle_types', '[
        {"key": "two_wheeler", "label": "Two wheeler"},
        {"key": "car",         "label": "Car"}
     ]'::jsonb),
    ('expense_types', '[
        {"key": "travel",  "label": "Local travel"},
        {"key": "toll",    "label": "Toll"},
        {"key": "parking", "label": "Parking"},
        {"key": "meal",    "label": "Meal"},
        {"key": "flight",  "label": "Flight"},
        {"key": "train",   "label": "Train"},
        {"key": "bus",     "label": "Bus"},
        {"key": "hotel",   "label": "Hotel"},
        {"key": "food",    "label": "Food"},
        {"key": "other",   "label": "Other"}
     ]'::jsonb),
    ('leave_sessions', '[
        {"key": "full",        "label": "Full day"},
        {"key": "first_half",  "label": "First half"},
        {"key": "second_half", "label": "Second half"}
     ]'::jsonb)
) AS k(key, value)
ON CONFLICT (org_id, key) DO NOTHING;

COMMIT;
