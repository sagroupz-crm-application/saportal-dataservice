-- Administration Phase 1 Part B2: dynamic value-band approvers.
-- Existing project approval_status/approval_level/approver_id values are not
-- changed. Only configuration JSON is normalized; runtime retains old fallback.
-- Rollback note: restore org_settings from a pre-migration backup if needed;
-- do not rewrite historical project approval rows.
BEGIN;

UPDATE org_settings os
SET value = (
    SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'max_amount',band.value->'max_amount',
        'approver_type',CASE COALESCE(band.value->>'approver_type',band.value->>'level','auto')
            WHEN 'auto' THEN 'auto_approve'
            WHEN 'vertical_head' THEN 'hierarchy_level'
            WHEN 'business_head' THEN 'hierarchy_level'
            WHEN 'auto_approve' THEN 'auto_approve'
            WHEN 'role' THEN 'role'
            WHEN 'person' THEN 'person'
            WHEN 'reporting_manager' THEN 'reporting_manager'
            WHEN 'org_unit_manager' THEN 'org_unit_manager'
            WHEN 'hierarchy_level' THEN 'hierarchy_level'
            ELSE 'reporting_manager' END,
        'approver_ref',CASE COALESCE(band.value->>'approver_type',band.value->>'level','auto')
            WHEN 'vertical_head' THEN 'manager'
            WHEN 'business_head' THEN 'director'
            ELSE NULLIF(band.value->>'approver_ref','') END,
        'label',COALESCE(NULLIF(band.value->>'label',''),CASE band.value->>'level'
            WHEN 'vertical_head' THEN 'Vertical head'
            WHEN 'business_head' THEN 'Business head'
            WHEN 'auto' THEN 'Auto approve' END)
    )) ORDER BY band.ord)
    FROM jsonb_array_elements(os.value) WITH ORDINALITY AS band(value,ord)
), updated_at=now()
WHERE os.key='approval_matrix' AND jsonb_typeof(os.value)='array'
  AND EXISTS (
      SELECT 1 FROM jsonb_array_elements(os.value) AS old_band(value)
      WHERE old_band.value ? 'level' OR NOT (old_band.value ? 'approver_type')
  );

COMMIT;
