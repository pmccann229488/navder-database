-- Navder Migration 023 structural/integrity verification.
-- TARGET: navder development database ONLY. Read-only; no data changes.
\set ON_ERROR_STOP on

DO $verify$
DECLARE v_count bigint;
BEGIN
    IF current_database() <> 'navder' THEN
        RAISE EXCEPTION 'Verification script is restricted to navder; current database is %', current_database();
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='btree_gist') THEN
        RAISE EXCEPTION 'btree_gist prerequisite is missing.';
    END IF;

    -- Required objects.
    IF to_regclass('design.customer') IS NULL
       OR to_regclass('design.poi_ownership') IS NULL
       OR to_regclass('design.asset_commission') IS NULL
       OR to_regclass('design.asset_access_grant') IS NULL
       OR to_regclass('design.standard_asset') IS NULL
       OR to_regclass('design.event_map_version_asset_replacement') IS NULL
       OR to_regclass('design.event_map_version_asset_replacement_representation') IS NULL
       OR to_regclass('design.event_map_version_asset_replacement_authorisation') IS NULL
       OR to_regclass('design.event_map_version_asset_replacement_freeze') IS NULL
       OR to_regclass('design.asset_representation_retirement') IS NULL THEN
        RAISE EXCEPTION 'One or more required Migration 023 tables are missing.';
    END IF;

    -- Required POI columns.
    SELECT count(*) INTO v_count
      FROM information_schema.columns
     WHERE table_schema='design' AND table_name='poi'
       AND column_name IN ('asset_id','elevation_m','rotation_x','rotation_y','rotation_z','rotation_w','scale_x','scale_y','scale_z');
    IF v_count <> 9 THEN RAISE EXCEPTION 'Expected nine asset/transform columns on design.poi; found %.', v_count; END IF;

    -- Constraints and exclusion guarantees.
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.poi_ownership'::regclass AND conname='poi_ownership_no_overlapping_periods' AND contype='x') THEN
        RAISE EXCEPTION 'POI ownership exclusion constraint is missing.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.asset_access_grant'::regclass AND conname='asset_access_grant_no_overlapping_periods' AND contype='x') THEN
        RAISE EXCEPTION 'Asset access grant exclusion constraint is missing.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.poi'::regclass AND conname='poi_rotation_normalised')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.poi'::regclass AND conname='poi_scale_finite_positive') THEN
        RAISE EXCEPTION 'Quaternion/scale validation constraints are missing.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.event_map_version_asset_replacement'::regclass AND conname='replacement_poi_version_fk')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.event_map_version_asset_replacement_representation'::regclass AND conname='replacement_representation_platform_valid')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.event_map_version_asset_replacement_representation'::regclass AND contype='f' AND confrelid='design.asset_representation'::regclass) THEN
        RAISE EXCEPTION 'POI-version or exact-representation foreign-key/validation constraints are missing.';
    END IF;

    -- Scanning-code assignment must only occur inside the nested commissioning trigger.
    IF position('pg_trigger_depth' IN pg_get_functiondef('design.guard_asset_scanning_code()'::regprocedure)) = 0 THEN
        RAISE EXCEPTION 'Scanning-code guard is missing nested-commission-trigger hardening.';
    END IF;

    -- Required guards.
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.event_map_version'::regclass AND tgname='event_map_version_replacement_approval_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.event_map_version_asset_replacement'::regclass AND tgname='replacement_authorisation_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.event_map_version_asset_replacement_representation'::regclass AND tgname='replacement_representation_current_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.event_map_version_asset_replacement_representation'::regclass AND tgname='replacement_representation_00_editable_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.asset'::regclass AND tgname='asset_scanning_code_guard' AND NOT tgisinternal) THEN
        RAISE EXCEPTION 'One or more Migration 023 enforcement triggers are missing.';
    END IF;

    -- Preserve Migration 022 asset and POI protection.
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.asset'::regclass AND tgname='asset_identity_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.asset_representation'::regclass AND tgname='asset_representation_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.poi'::regclass AND tgname='event_map_version_content_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.poi'::regclass AND tgname='poi_version_ownership_guard' AND NOT tgisinternal) THEN
        RAISE EXCEPTION 'An existing Migration 022 or POI lifecycle trigger is missing.';
    END IF;

    -- Replacement rows must not duplicate POI placement/orientation/scale.
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
         WHERE table_schema='design' AND table_name='event_map_version_asset_replacement'
           AND column_name IN ('geometry','elevation_m','rotation_x','rotation_y','rotation_z','rotation_w','scale_x','scale_y','scale_z')
    ) THEN
        RAISE EXCEPTION 'Replacement table duplicates POI placement fields; transforms must remain POI-owned.';
    END IF;

    -- No inconsistent standard/bespoke classifications or broken scan codes.
    IF EXISTS (SELECT 1 FROM design.standard_asset s JOIN design.asset_commission c USING(asset_id)) THEN
        RAISE EXCEPTION 'An asset is classified as both standard and commissioned bespoke.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM design.asset a
         WHERE a.scanning_code IS NOT NULL
           AND (NOT EXISTS (SELECT 1 FROM design.asset_commission c WHERE c.asset_id=a.asset_id)
                OR EXISTS (SELECT 1 FROM design.standard_asset s WHERE s.asset_id=a.asset_id))
    ) THEN
        RAISE EXCEPTION 'Scanning code classification invariant failed.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM design.event_map_version_asset_replacement x
        JOIN design.poi p ON p.poi_id=x.poi_id AND p.event_map_version_id=x.event_map_version_id
        WHERE p.asset_id IS DISTINCT FROM x.standard_asset_id
    ) THEN
        RAISE EXCEPTION 'A replacement standard asset does not match its version-specific POI asset_id.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM design.event_map_version_asset_replacement x
        LEFT JOIN design.event_map_version_asset_replacement_authorisation a USING(replacement_id)
        JOIN design.event_map_version_asset_replacement_freeze f USING(event_map_version_id)
        WHERE a.replacement_id IS NULL
    ) THEN
        RAISE EXCEPTION 'A frozen Event Map Version has a replacement without an approval authorisation snapshot.';
    END IF;

    RAISE NOTICE 'PASS: Migration 023 objects, constraints, triggers and integrity checks.';
END;
$verify$;

-- Useful inventory for operator review.
SELECT 'customer' AS object_name, count(*) AS row_count FROM design.customer
UNION ALL SELECT 'poi_ownership', count(*) FROM design.poi_ownership
UNION ALL SELECT 'asset_commission', count(*) FROM design.asset_commission
UNION ALL SELECT 'asset_access_grant', count(*) FROM design.asset_access_grant
UNION ALL SELECT 'standard_asset', count(*) FROM design.standard_asset
UNION ALL SELECT 'event_map_version_asset_replacement', count(*) FROM design.event_map_version_asset_replacement
UNION ALL SELECT 'replacement_representation', count(*) FROM design.event_map_version_asset_replacement_representation
UNION ALL SELECT 'replacement_authorisation', count(*) FROM design.event_map_version_asset_replacement_authorisation
UNION ALL SELECT 'replacement_freeze', count(*) FROM design.event_map_version_asset_replacement_freeze
ORDER BY object_name;
