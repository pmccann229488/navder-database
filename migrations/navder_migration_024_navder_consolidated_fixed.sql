-- ============================================================================
-- NAVDER STUDIO — CONSOLIDATED MIGRATION 024 FOR navder
--
-- Purpose: bring the navder development database from the Migration 023
-- baseline to the Migration 024 schema represented by navder_migration_test.
--
-- Preconditions: take and verify a fresh full backup of navder; execute as the
-- database owner/superuser; ensure no concurrent schema changes are running.
-- This is a one-time, transactional migration. It intentionally aborts if any
-- Migration 024 objects are already present or the Migration 023 baseline is
-- not detected. It does not migrate application data between databases.
--
-- IMPORTANT: this file is adapted from the supplied fixed3 SQL source. It has
-- not been executed against a live PostgreSQL server in this environment. Run
-- first against a restored copy of navder, verify, then run against navder.
--
-- Key decisions:
--   * Existing WGS84 geometry is renamed geographic_geometry; no data rewrite.
--   * New geometry is local ENU XYZ, metres, SRID 0.
--   * Base Map Version survey/frame/transform metadata freezes at approval;
--     alignment inputs also freeze when the first immutable environment
--     representation revision is created.
--   * Environment representation identities and revisions are first-class,
--     immutable records. Per-revision source records preserve source CRS/units,
--     exact source-to-ENU transformations, software/dependencies and validation.
--     Spatial assets and processing runs belong to a specific representation
--     revision, not merely to a Base Map Version.
--   * Horizontal and vertical accuracy have independent KNOWN/ESTIMATED/UNKNOWN
--     statuses. UNKNOWN requires a NULL numeric value and does not block approval.
--   * Runtime publication records pin both an Event Map Version and the exact
--     environment representation revision and approved runtime assets used.
--   * New ENU junctions and ordinary path segments belong to an explicit
--     navigation level in their own Event Map Version; vertical-transition
--     path segments are level-to-level links rather than single-level segments.
--   * Path connectors, zone connectors and termini are explicit level-scoped
--     graph anchors; zones themselves may span multiple levels.
--   * Transition landing connectors are independent of traversal-path outer
--     endpoints. Direct transition-to-transition hand-offs are checked at approval.
--   * A shared path-segment membership ledger and unique key enforce ordinary-vs-
--     transition and cross-transition exclusivity for every DML writer.
--   * Ordinary path-to-transition graph connectivity is a mandatory Studio API
--     server-side approval check; only a dedicated approval capability may update
--     Event Map Version status.
--   * Spatial assets, processing runs and validation reports are append-only
--     and may be registered against DRAFT or APPROVED Base Map Versions.
--   * Alignment fingerprints and binary checksums are separate SHA-256 values.
--   * Asset processing cannot write navigation component tables.
--   * No application login memberships are assigned by this migration.
-- ============================================================================

BEGIN;

-- ----------------------------- PREFLIGHT ------------------------------------
DO $preflight$
DECLARE t text;
BEGIN
    IF current_database() <> 'navder' THEN
        RAISE EXCEPTION 'MIGRATION 024 GUARD: expected navder; current database is %', current_database();
    END IF;
    IF to_regclass('design.base_map_version') IS NULL
       OR to_regclass('design.event_map_version') IS NULL
       OR to_regclass('design.map_component_identity') IS NULL
       OR to_regclass('design.path_segment') IS NULL THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: expected Migration 023 baseline objects are missing';
    END IF;
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema='design'
          AND table_name IN ('junction','path_segment','path_connector','poi','terminus','zone','zone_connector')
          AND column_name='geographic_geometry'
    ) THEN
        RAISE EXCEPTION 'Migration 024 appears partially or fully applied';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='navder_studio_design_rw') THEN
        RAISE EXCEPTION 'Required existing role navder_studio_design_rw is missing';
    END IF;
    IF EXISTS (
      SELECT 1 FROM pg_roles
      WHERE rolname='navder_studio_design_rw' AND (rolsuper OR rolbypassrls)
    ) THEN
      RAISE EXCEPTION 'navder_studio_design_rw must not be SUPERUSER or BYPASSRLS';
    END IF;
    IF to_regclass('design.event_map') IS NULL OR to_regclass('design.ramp') IS NULL
       OR to_regclass('design.flight') IS NULL OR to_regclass('design.escalator') IS NULL
       OR to_regclass('design.elevator') IS NULL OR to_regclass('design.junction') IS NULL
       OR to_regclass('design.path_connector') IS NULL OR to_regclass('design.poi') IS NULL
       OR to_regclass('design.terminus') IS NULL OR to_regclass('design.zone') IS NULL
       OR to_regclass('design.zone_connector') IS NULL THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: one or more required Migration 023 component tables are missing';
    END IF;
    IF to_regprocedure('design.enforce_event_map_version_content_editable()') IS NULL
       OR to_regprocedure('design.enforce_base_map_version_immutability()') IS NULL THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: required Migration 021 lifecycle functions are missing';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.base_map_version'::regclass AND tgname='base_map_version_immutability_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.junction'::regclass AND tgname='event_map_version_content_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.poi'::regclass AND tgname='poi_version_ownership_guard' AND NOT tgisinternal)
       OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.path_segment'::regclass AND tgname='path_segment_version_ownership_guard' AND NOT tgisinternal) THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: expected Migration 021/023 lifecycle or ownership triggers are missing';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.base_map_version'::regclass AND conname='base_map_version_approved_coordinates_complete')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.event_map'::regclass AND conname='event_map_event_and_id_unique')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.event_map_version'::regclass AND conname='event_map_version_event_map_pair_unique')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.junction'::regclass AND conname='junction_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.path_segment'::regclass AND conname='path_segment_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.path_connector'::regclass AND conname='path_connector_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.poi'::regclass AND conname='poi_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.terminus'::regclass AND conname='terminus_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.zone'::regclass AND conname='zone_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.zone_connector'::regclass AND conname='zone_connector_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.ramp'::regclass AND conname='ramp_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.flight'::regclass AND conname='flight_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.escalator'::regclass AND conname='escalator_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.elevator'::regclass AND conname='elevator_version_component_uq')
       OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.map_component_identity'::regclass AND conname='map_component_identity_composite_key') THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: one or more expected Migration 023 composite unique keys are missing';
    END IF;
    FOREACH t IN ARRAY ARRAY[
      'base_map_version_transform_pipeline','base_map_version_transform_operation',
      'base_map_version_transform_resource','base_map_version_transform_operation_resource',
      'base_map_version_control_point','environment_representation',
      'environment_representation_revision','environment_representation_revision_source','base_map_version_spatial_asset',
      'base_map_version_spatial_asset_processing_run','base_map_version_spatial_asset_validation',
      'base_map_version_spatial_asset_runtime_approval','event_map_version_runtime_publication',
      'event_map_version_runtime_publication_asset','navigation_level','ramp_path_segment',
      'flight_path_segment','escalator_path_segment','path_segment_membership_claim','elevator_stop','elevator_stop_connection',
      'hazard','hazard_path','crossing'
    ] LOOP
      IF to_regclass('design.'||t) IS NOT NULL THEN
        RAISE EXCEPTION 'Migration 024 preflight failed: object design.% already exists',t;
      END IF;
    END LOOP;
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema='design' AND (
        (table_name='base_map_version' AND column_name IN ('geospatial_profile_version','absolute_vertical_reference_status','horizontal_accuracy_status','vertical_accuracy_status','alignment_fingerprint_payload')) OR
        (table_name='event_map_version' AND column_name='geometry_contract_version') OR
        (table_name IN ('ramp','flight','escalator') AND column_name='from_navigation_level_id') OR
        (table_name IN ('junction','path_segment','path_connector','zone_connector','terminus') AND column_name='navigation_level_id') OR
        (table_name IN ('ramp','flight','escalator') AND column_name IN ('from_path_connector_id','to_path_connector_id','endpoint_tolerance_m'))
      )
    ) THEN
      RAISE EXCEPTION 'Migration 024 preflight failed: one or more Migration 024 columns already exist';
    END IF;
    IF EXISTS (
      SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='design' AND p.proname IN (
        'guard_bmv_reference_child_draft_append_only','validate_bmv_profile_and_freeze',
        'guard_environment_representation_immutable','validate_environment_representation_identity',
        'validate_environment_representation_revision','validate_environment_representation_revision_source','guard_bmv_spatial_append_only',
        'validate_spatial_asset_registration','validate_spatial_processing_run',
        'validate_spatial_validation_report','validate_runtime_asset_approval',
        'validate_event_map_version_runtime_publication','validate_runtime_publication_asset',
        'ensure_runtime_publication_has_assets','guard_event_map_version_runtime_publication',
        'set_event_map_geometry_contract',
        'guard_enu_component_geometry','validate_event_map_enu_approval',
        'guard_transition_navigation_levels','guard_transition_segment_exclusivity',
        'guard_enu_navigation_level_membership','guard_navigation_level_profile',
        'validate_crossing_path_endpoints','guard_m024_component_identity',
        'guard_hazard_geometry_contract','guard_poi_access_level_contract',
        'validate_transition_geometry','claim_path_segment_membership',
        'sync_ordinary_path_segment_membership_claim','sync_transition_path_segment_membership_claim'
      )
    ) THEN
      RAISE EXCEPTION 'Migration 024 preflight failed: one or more Migration 024 functions already exist';
    END IF;
END;
$preflight$;

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;
DO $crypto_preflight$
BEGIN
  IF to_regprocedure('public.digest(bytea,text)') IS NULL THEN
    RAISE EXCEPTION 'pgcrypto public.digest(bytea,text) is required for fingerprint and operation checksum verification';
  END IF;
END;
$crypto_preflight$;

-- ---------------------- A. BASE MAP VERSION PROFILE -------------------------
-- Existing rows are not updated. NULL profile/status means legacy metadata.
-- vertical_datum remains the absolute reference used by existing poi.elevation_m.
-- For new profiles it may be NULL only when status is UNKNOWN/NOT_APPLICABLE.

ALTER TABLE design.base_map_version
    ALTER COLUMN vertical_datum DROP NOT NULL,
    ADD COLUMN geospatial_profile_version text,
    ADD COLUMN absolute_vertical_reference_status text,
    ADD COLUMN source_horizontal_crs jsonb,
    ADD COLUMN source_vertical_crs jsonb,
    ADD COLUMN source_height_convention text,
    ADD COLUMN source_horizontal_unit text,
    ADD COLUMN source_vertical_unit text,
    ADD COLUMN source_coordinate_epoch numeric(12,6),
    ADD COLUMN local_frame_definition jsonb,
    ADD COLUMN horizontal_accuracy_status text,
    ADD COLUMN horizontal_accuracy_m numeric(20,9),
    ADD COLUMN vertical_accuracy_status text,
    ADD COLUMN vertical_accuracy_m numeric(20,9),
    ADD COLUMN survey_control_summary jsonb,
    ADD COLUMN survey_provenance jsonb,
    ADD COLUMN local_frame_origin public.geometry(Point,4326),
    ADD COLUMN ellipsoidal_origin_height_m numeric(20,9),
    ADD COLUMN ellipsoidal_origin_height_provenance jsonb,
    ADD COLUMN alignment_fingerprint_schema text,
    ADD COLUMN alignment_fingerprint_payload bytea,
    ADD COLUMN alignment_fingerprint_sha256 char(64);

-- Replace the legacy approval-coordinate check with a dual legacy/new-profile
-- condition. Existing approved legacy rows remain valid; new profile rows use
-- the 2D geographic ENU-frame origin and explicit transformation records rather
-- than fabricating a Z value in the legacy PointZ coordinate_origin column.
ALTER TABLE design.base_map_version
  DROP CONSTRAINT base_map_version_approved_coordinates_complete;

ALTER TABLE design.base_map_version
    ADD CONSTRAINT base_map_version_approved_coordinates_complete CHECK (
      status='DRAFT'
      OR (
        geospatial_profile_version IS NULL
        AND coordinate_origin IS NOT NULL
        AND local_coordinate_system IS NOT NULL
        AND length(btrim(local_coordinate_system))>0
        AND local_to_geographic_transform IS NOT NULL
      )
      OR (
        geospatial_profile_version='NAVDER_GEOSPATIAL_V2'
        AND local_frame_origin IS NOT NULL
        AND local_frame_definition IS NOT NULL
        AND alignment_fingerprint_sha256 IS NOT NULL
      )
    );

ALTER TABLE design.base_map_version
    ADD CONSTRAINT base_map_version_geospatial_profile_ck
        CHECK (geospatial_profile_version IS NULL OR geospatial_profile_version='NAVDER_GEOSPATIAL_V2'),
    ADD CONSTRAINT base_map_version_vertical_reference_status_ck
        CHECK (absolute_vertical_reference_status IS NULL OR absolute_vertical_reference_status IN ('KNOWN','UNKNOWN','NOT_APPLICABLE')),
    ADD CONSTRAINT base_map_version_vertical_reference_value_ck
        CHECK (
          absolute_vertical_reference_status IS NULL
          OR (absolute_vertical_reference_status='KNOWN' AND vertical_datum IS NOT NULL AND btrim(vertical_datum)<>'')
          OR (absolute_vertical_reference_status IN ('UNKNOWN','NOT_APPLICABLE') AND vertical_datum IS NULL)
        ),
    ADD CONSTRAINT base_map_version_geospatial_json_ck
        CHECK (
          (source_horizontal_crs IS NULL OR jsonb_typeof(source_horizontal_crs)='object') AND
          (source_vertical_crs IS NULL OR jsonb_typeof(source_vertical_crs)='object') AND
          (local_frame_definition IS NULL OR jsonb_typeof(local_frame_definition)='object') AND
          (survey_control_summary IS NULL OR jsonb_typeof(survey_control_summary)='object') AND
          (survey_provenance IS NULL OR jsonb_typeof(survey_provenance)='object')
        ),
    ADD CONSTRAINT base_map_version_accuracy_status_ck
        CHECK (
          (horizontal_accuracy_status IS NULL OR horizontal_accuracy_status IN ('KNOWN','ESTIMATED','UNKNOWN')) AND
          (vertical_accuracy_status IS NULL OR vertical_accuracy_status IN ('KNOWN','ESTIMATED','UNKNOWN'))
        ),
    ADD CONSTRAINT base_map_version_accuracy_ck
        CHECK (
          ((horizontal_accuracy_status IN ('KNOWN','ESTIMATED') AND horizontal_accuracy_m IS NOT NULL AND horizontal_accuracy_m >= 0 AND horizontal_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) OR
           (horizontal_accuracy_status='UNKNOWN' AND horizontal_accuracy_m IS NULL) OR
           (horizontal_accuracy_status IS NULL AND horizontal_accuracy_m IS NULL)) AND
          ((vertical_accuracy_status IN ('KNOWN','ESTIMATED') AND vertical_accuracy_m IS NOT NULL AND vertical_accuracy_m >= 0 AND vertical_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) OR
           (vertical_accuracy_status='UNKNOWN' AND vertical_accuracy_m IS NULL) OR
           (vertical_accuracy_status IS NULL AND vertical_accuracy_m IS NULL)) AND
          (source_coordinate_epoch IS NULL OR source_coordinate_epoch NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))
        ),
    ADD CONSTRAINT base_map_version_local_frame_origin_ck CHECK (
      local_frame_origin IS NULL OR
      (NOT ST_IsEmpty(local_frame_origin) AND
       ST_X(local_frame_origin) BETWEEN -180.0 AND 180.0 AND
       ST_Y(local_frame_origin) BETWEEN -90.0 AND 90.0 AND
       ST_X(local_frame_origin) > '-Infinity'::double precision AND ST_X(local_frame_origin) < 'Infinity'::double precision AND
       ST_Y(local_frame_origin) > '-Infinity'::double precision AND ST_Y(local_frame_origin) < 'Infinity'::double precision)
    ),
    ADD CONSTRAINT base_map_version_ellipsoidal_origin_ck CHECK (
      (ellipsoidal_origin_height_m IS NULL AND ellipsoidal_origin_height_provenance IS NULL) OR
      (ellipsoidal_origin_height_m IS NOT NULL AND ellipsoidal_origin_height_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND ellipsoidal_origin_height_provenance IS NOT NULL AND jsonb_typeof(ellipsoidal_origin_height_provenance)='object')
    ),
    ADD CONSTRAINT base_map_version_alignment_fingerprint_ck
        CHECK (
          (alignment_fingerprint_schema IS NULL AND alignment_fingerprint_payload IS NULL AND alignment_fingerprint_sha256 IS NULL)
          OR
          (alignment_fingerprint_schema='NAVDER_ALIGNMENT_V1'
           AND alignment_fingerprint_payload IS NOT NULL
           AND alignment_fingerprint_sha256 IS NOT NULL
           AND alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$'
           AND encode(public.digest(alignment_fingerprint_payload,'sha256'),'hex')=alignment_fingerprint_sha256)
        );

COMMENT ON COLUMN design.base_map_version.horizontal_srid IS
'Geographic presentation/output CRS retained as EPSG:4326. Original survey CRS is recorded separately in source_horizontal_crs.';
COMMENT ON COLUMN design.base_map_version.horizontal_accuracy_status IS
'Accuracy classification independent of the numeric value: KNOWN is supported by formal/source evidence; ESTIMATED is an explicitly estimated value; UNKNOWN means no defensible value is available and requires horizontal_accuracy_m NULL. UNKNOWN is valid for approval of a manually constructed Base Map.';
COMMENT ON COLUMN design.base_map_version.vertical_accuracy_status IS
'Accuracy classification independent of the numeric value: KNOWN is supported by formal/source evidence; ESTIMATED is an explicitly estimated value; UNKNOWN means no defensible value is available and requires vertical_accuracy_m NULL. UNKNOWN is valid for approval.';
COMMENT ON COLUMN design.base_map_version.vertical_datum IS
'Absolute vertical reference for legacy POI elevation_m semantics and new records only when absolute_vertical_reference_status=KNOWN. Never inferred.';
COMMENT ON COLUMN design.base_map_version.absolute_vertical_reference_status IS
'KNOWN, UNKNOWN or NOT_APPLICABLE. Legacy rows remain NULL. UNKNOWN and NOT_APPLICABLE require vertical_datum NULL.';
COMMENT ON COLUMN design.base_map_version.local_frame_origin IS
'WGS84 2D geographic origin for the ENU frame. It is separate from legacy coordinate_origin PointZ and does not invent an absolute height.';
COMMENT ON COLUMN design.base_map_version.source_vertical_crs IS
'Original survey vertical CRS definition or an explicit documented unknown state. Separate from the absolute vertical reference and local ENU frame.';
COMMENT ON COLUMN design.base_map_version.local_frame_definition IS
'Machine-readable local right-handed ENU frame: X East, Y North, Z Up, metres; origin/reference and orientation are explicit.';
COMMENT ON COLUMN design.base_map_version.ellipsoidal_origin_height_m IS
'WGS 84 ellipsoidal height of the ENU origin, only when established by survey/control or a recorded reproducible vertical transformation. Never infer from an unknown absolute vertical reference.';
COMMENT ON COLUMN design.base_map_version.alignment_fingerprint_payload IS
'Canonical NAVDER_ALIGNMENT_V1 payload bytes. The definitive ordered field list, data types, normalisation and encoding are specified in the migration contract comment below and in the matching Migration 024 review notes.';
COMMENT ON COLUMN design.base_map_version.alignment_fingerprint_sha256 IS
'Lowercase SHA-256 hex digest of alignment_fingerprint_payload. This is a spatial-alignment fingerprint, not a binary checksum.';

-- DEFINITIVE NAVDER_ALIGNMENT_V1 FINGERPRINT CONTRACT
-- Ordered payload fields (field names are canonical and case-sensitive):
-- 01 schema_version                         text; constant NAVDER_ALIGNMENT_V1
-- 02 geospatial_profile_version             text; NAVDER_GEOSPATIAL_V2
-- 03 absolute_vertical_reference_status     text; KNOWN|UNKNOWN|NOT_APPLICABLE
-- 04 absolute_vertical_reference_name       text; design.base_map_version.vertical_datum
-- 05 source_horizontal_crs                  jsonb object
-- 06 source_vertical_crs                    jsonb object; unknown/N/A is explicit in its status member
-- 07 source_height_convention               text
-- 08 source_horizontal_unit                 text
-- 09 source_vertical_unit                   text
-- 10 source_coordinate_epoch                numeric(12,6)
-- 11 local_frame_definition                 jsonb object; required keys frame_type,
--    frame_version, axis_order, handedness, linear_unit, scale_factor, north_orientation_deg;
--    axis_order is [east,north,up], handedness RIGHT_HANDED, linear_unit metre;
--    scale_factor and north_orientation_deg are fixed-scale 12-decimal strings
-- 12 local_frame_origin_latitude_deg        numeric(20,12), extracted from Point Y
-- 13 local_frame_origin_longitude_deg       numeric(20,12), extracted from Point X
-- 14 ellipsoidal_origin_height_m            numeric(20,9), WGS84 ellipsoidal height
-- 15 ellipsoidal_origin_height_reference    text; WGS84_ELLIPSOIDAL or NULL
-- 16 ellipsoidal_origin_height_provenance   jsonb object or NULL
-- 17 transform_operation_manifest           jsonb array; all four directional
--    pipelines ordered by pipeline_type. Each pipeline includes pipeline_version,
--    source_crs_definition, target_crs_definition, coordinate_epoch, declared
--    accuracy and provenance; its operations are ordered by stage_no and include
--    definition_format, definition_sha256, parameters, software/database versions,
--    epoch, accuracy and provenance. Numeric epoch/accuracy/parameters use the
--    fixed scales described below. Control-point IDs/adjustment evidence that affect
--    alignment must be represented in operation parameters/provenance or resources.
-- 18 transform_resource_manifest            jsonb array; ordered by pipeline_type,
--    stage_no, resource_role, resource_kind, resource_name, resource_version,
--    checksum_sha256, then canonical JCS bytes as a deterministic tie-breaker;
--    includes every resource dependency and provenance used by each operation
--
-- Canonical types and normalisation:
-- * Text: Unicode NFC, UTF-8, no locale-sensitive conversion. Preserve meaningful
--   whitespace; schema-required nonblank fields are rejected before serialisation.
-- * Numeric scalar fields: base-10 fixed decimal at their declared scale (12 for
--   latitude/longitude, 9 for heights/linear values/accuracy, 6 for coordinate
--   epoch); round half away from zero; negative zero becomes positive zero.
-- * JSONB values: RFC 8785 JSON Canonicalization Scheme (JCS), UTF-8; object keys
--   sorted by JCS, arrays retain their defined order. JSON numbers must be finite
--   and use JCS number canonicalisation. Declared physical values embedded in the
--   frame/operation manifests (including parameters, epochs, accuracies, scale and
--   orientation) are fixed-scale decimal strings: 12 for angles/scale, 6 for epoch,
--   9 for metre/accuracy values. Other provenance/CRS JSON numbers use JCS. Unknown/
--   N/A CRS states must be explicit JSON status values; omitted and JSON-null
--   members are not interchangeable.
-- * Each field is emitted in the fixed order above as
--   <key UTF-8 byte length>:<key><value UTF-8 byte length>:<value>\n.
--   SQL NULL is exactly -1: (no value bytes); empty text is 0:; numeric zero is
--   an ordinary fixed-scale zero. UNKNOWN and NOT_APPLICABLE are literal enum
--   strings, never encoded as SQL NULL. A known vertical datum is its text value;
--   UNKNOWN/NOT_APPLICABLE require vertical_datum NULL.
-- * The exact concatenated UTF-8 bytes are stored in alignment_fingerprint_payload.
--   SHA-256 is computed over those exact bytes and stored as 64 lowercase hex
--   characters in alignment_fingerprint_sha256. The database checks this digest.
--   API and asset worker must share one serializer and the same published test
--   vectors; neither may construct a subtly different field order or encoding.
-- * binary_sha256 is independently computed over the exact raw asset-file bytes.
--   It is not included as a substitute for the alignment fingerprint and does
--   not change merely because a spatially aligned asset is re-encoded.

-- -------------------- B. TRANSFORMATION MODEL -------------------------------
CREATE TABLE design.base_map_version_transform_pipeline (
    transform_pipeline_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    pipeline_type text NOT NULL,
    pipeline_version integer NOT NULL DEFAULT 1,
    source_crs_definition jsonb NOT NULL,
    target_crs_definition jsonb NOT NULL,
    coordinate_epoch numeric(12,6),
    declared_accuracy_m numeric(20,9),
    provenance jsonb NOT NULL,
    pipeline_status text NOT NULL DEFAULT 'DRAFT',
    unavailable_reason text,
    approved_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_transform_pipeline_status_ck CHECK(pipeline_status IN ('DRAFT','READY','UNAVAILABLE')),
    CONSTRAINT bmv_transform_pipeline_status_reason_ck CHECK((pipeline_status='UNAVAILABLE' AND unavailable_reason IS NOT NULL AND btrim(unavailable_reason)<>'') OR (pipeline_status<>'UNAVAILABLE' AND unavailable_reason IS NULL)),
    CONSTRAINT bmv_transform_pipeline_type_ck CHECK (pipeline_type IN (
      'SOURCE_TO_ENU','ENU_TO_SOURCE','ENU_TO_WGS84_3D','WGS84_3D_TO_ENU')),
    CONSTRAINT bmv_transform_pipeline_version_ck CHECK (pipeline_version > 0),
    CONSTRAINT bmv_transform_pipeline_accuracy_ck CHECK ((declared_accuracy_m IS NULL OR (declared_accuracy_m >= 0 AND declared_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND (coordinate_epoch IS NULL OR coordinate_epoch NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))),
    CONSTRAINT bmv_transform_pipeline_provenance_ck CHECK (jsonb_typeof(provenance)='object'),
    CONSTRAINT bmv_transform_pipeline_source_ck CHECK (jsonb_typeof(source_crs_definition)='object'),
    CONSTRAINT bmv_transform_pipeline_target_ck CHECK (jsonb_typeof(target_crs_definition)='object'),
    CONSTRAINT bmv_transform_pipeline_wgs84_3d_ck CHECK (
      (pipeline_type='ENU_TO_WGS84_3D' AND target_crs_definition->>'authority'='EPSG' AND target_crs_definition->>'code'='4979'
       AND target_crs_definition->'axis_order'='["latitude","longitude","ellipsoidal_height"]'::jsonb)
      OR (pipeline_type='WGS84_3D_TO_ENU' AND source_crs_definition->>'authority'='EPSG' AND source_crs_definition->>'code'='4979'
       AND source_crs_definition->'axis_order'='["latitude","longitude","ellipsoidal_height"]'::jsonb)
      OR pipeline_type IN ('SOURCE_TO_ENU','ENU_TO_SOURCE')),
    CONSTRAINT bmv_transform_pipeline_unique UNIQUE(base_map_version_id,pipeline_type),
    CONSTRAINT bmv_transform_pipeline_version_id_uq UNIQUE(base_map_version_id,transform_pipeline_id),
    CONSTRAINT bmv_transform_pipeline_bmv_fk FOREIGN KEY(base_map_version_id)
      REFERENCES design.base_map_version(base_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
COMMENT ON COLUMN design.base_map_version_transform_pipeline.pipeline_status IS
'READY means executable and fully resourced. UNAVAILABLE means the required transformation cannot currently be reproduced; in particular WGS84 ellipsoidal-height output requires a provenance-backed ellipsoidal origin height. An unavailable pipeline must cause the API to return an explicit unavailable result, never an assumed height.';
COMMENT ON TABLE design.base_map_version_transform_pipeline IS 'Exactly four directional pipelines are required per new-profile Base Map Version: SOURCE_TO_ENU, ENU_TO_SOURCE, ENU_TO_WGS84_3D and WGS84_3D_TO_ENU. The attendee-facing pair is based on EPSG:4979 and is independent of source survey CRS.';

CREATE TABLE design.base_map_version_transform_operation (
    transform_operation_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    transform_pipeline_id bigint NOT NULL,
    stage_no integer NOT NULL,
    operation_name text NOT NULL,
    definition_format text NOT NULL,
    executable_definition text NOT NULL,
    parameters jsonb NOT NULL DEFAULT '{}'::jsonb,
    software_name text NOT NULL,
    software_version text NOT NULL,
    database_version text,
    coordinate_epoch numeric(12,6),
    declared_accuracy_m numeric(20,9),
    definition_sha256 char(64) NOT NULL,
    provenance jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_transform_operation_stage_ck CHECK(stage_no > 0),
    CONSTRAINT bmv_transform_operation_format_ck CHECK(definition_format IN ('PROJ_PIPELINE','PROJJSON','WKT2','OTHER_EXECUTABLE')),
    CONSTRAINT bmv_transform_operation_nonblank_ck CHECK(btrim(operation_name)<>'' AND btrim(executable_definition)<>'' AND btrim(software_name)<>'' AND btrim(software_version)<>''),
    CONSTRAINT bmv_transform_operation_hash_ck CHECK(definition_sha256 ~ '^[0-9a-f]{64}$' AND encode(public.digest(convert_to(executable_definition,'UTF8'),'sha256'),'hex')=definition_sha256),
    CONSTRAINT bmv_transform_operation_parameters_ck CHECK(jsonb_typeof(parameters)='object' AND jsonb_typeof(provenance)='object'),
    CONSTRAINT bmv_transform_operation_accuracy_ck CHECK((declared_accuracy_m IS NULL OR (declared_accuracy_m >= 0 AND declared_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND (coordinate_epoch IS NULL OR coordinate_epoch NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))),
    CONSTRAINT bmv_transform_operation_stage_uq UNIQUE(transform_pipeline_id,stage_no),
    CONSTRAINT bmv_transform_operation_version_id_uq UNIQUE(base_map_version_id,transform_operation_id),
    CONSTRAINT bmv_transform_operation_pipeline_fk FOREIGN KEY(base_map_version_id,transform_pipeline_id)
      REFERENCES design.base_map_version_transform_pipeline(base_map_version_id,transform_pipeline_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE design.base_map_version_transform_resource (
    transform_resource_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    resource_kind text NOT NULL,
    resource_name text NOT NULL,
    resource_version text NOT NULL,
    resource_uri text NOT NULL,
    checksum_sha256 char(64) NOT NULL,
    file_size_bytes bigint,
    provenance jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_transform_resource_hash_ck CHECK(checksum_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT bmv_transform_resource_size_ck CHECK(file_size_bytes IS NULL OR file_size_bytes >= 0),
    CONSTRAINT bmv_transform_resource_nonblank_ck CHECK(btrim(resource_kind)<>'' AND btrim(resource_name)<>'' AND btrim(resource_version)<>'' AND btrim(resource_uri)<>''),
    CONSTRAINT bmv_transform_resource_provenance_ck CHECK(jsonb_typeof(provenance)='object'),
    CONSTRAINT bmv_transform_resource_version_id_uq UNIQUE(base_map_version_id,transform_resource_id),
    CONSTRAINT bmv_transform_resource_bmv_fk FOREIGN KEY(base_map_version_id)
      REFERENCES design.base_map_version(base_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE design.base_map_version_transform_operation_resource (
    base_map_version_id bigint NOT NULL,
    transform_operation_id bigint NOT NULL,
    transform_resource_id bigint NOT NULL,
    resource_role text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(transform_operation_id,transform_resource_id),
    CONSTRAINT bmv_transform_op_resource_role_ck CHECK(btrim(resource_role)<>''),
    CONSTRAINT bmv_transform_op_resource_operation_fk FOREIGN KEY(base_map_version_id,transform_operation_id)
      REFERENCES design.base_map_version_transform_operation(base_map_version_id,transform_operation_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_transform_op_resource_resource_fk FOREIGN KEY(base_map_version_id,transform_resource_id)
      REFERENCES design.base_map_version_transform_resource(base_map_version_id,transform_resource_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE design.base_map_version_control_point (
    control_point_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    control_code text NOT NULL,
    control_role text NOT NULL,
    source_x numeric(30,12) NOT NULL,
    source_y numeric(30,12) NOT NULL,
    source_z numeric(30,12),
    local_east_m numeric(30,9) NOT NULL,
    local_north_m numeric(30,9) NOT NULL,
    local_up_m numeric(30,9) NOT NULL,
    horizontal_accuracy_m numeric(20,9),
    vertical_accuracy_m numeric(20,9),
    residual_east_m numeric(20,9),
    residual_north_m numeric(20,9),
    residual_up_m numeric(20,9),
    metadata jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_control_point_code_uq UNIQUE(base_map_version_id,control_code),
    CONSTRAINT bmv_control_point_nonblank_ck CHECK(btrim(control_code)<>'' AND btrim(control_role)<>''),
    CONSTRAINT bmv_control_point_metadata_ck CHECK(metadata IS NULL OR jsonb_typeof(metadata)='object'),
    CONSTRAINT bmv_control_point_coordinates_ck CHECK(
      source_x NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      source_y NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      (source_z IS NULL OR source_z NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) AND
      local_east_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      local_north_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      local_up_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)),
    CONSTRAINT bmv_control_point_accuracy_ck CHECK((horizontal_accuracy_m IS NULL OR (horizontal_accuracy_m>=0 AND horizontal_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND (vertical_accuracy_m IS NULL OR (vertical_accuracy_m>=0 AND vertical_accuracy_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND (residual_east_m IS NULL OR residual_east_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) AND (residual_north_m IS NULL OR residual_north_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) AND (residual_up_m IS NULL OR residual_up_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))),
    CONSTRAINT bmv_control_point_bmv_fk FOREIGN KEY(base_map_version_id)
      REFERENCES design.base_map_version(base_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

-- ---------------- C. ENVIRONMENT REPRESENTATION IDENTITY / REVISION --------
-- A representation is a stable logical depiction of one Base Map Version.
-- Each replacement or materially revised depiction receives a new immutable
-- revision. Assets and processing lineage are scoped to that revision. Multiple
-- independent representations (for example, a block model and a drone model)
-- may belong to this same Base Map Version when they share its approved
-- geographic reference and exact alignment fingerprint. Registering or replacing
-- a representation does not create or modify navigation components.

CREATE TABLE design.environment_representation (
    environment_representation_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    representation_code text NOT NULL,
    name text NOT NULL,
    representation_kind text NOT NULL,
    description text,
    created_by text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT environment_representation_code_ck CHECK(btrim(representation_code)<>''),
    CONSTRAINT environment_representation_name_ck CHECK(btrim(name)<>''),
    CONSTRAINT environment_representation_kind_ck CHECK(btrim(representation_kind)<>''),
    CONSTRAINT environment_representation_created_by_ck CHECK(btrim(created_by)<>''),
    CONSTRAINT environment_representation_code_uq UNIQUE(base_map_version_id,representation_code),
    CONSTRAINT environment_representation_version_id_uq UNIQUE(base_map_version_id,environment_representation_id),
    CONSTRAINT environment_representation_bmv_fk FOREIGN KEY(base_map_version_id)
      REFERENCES design.base_map_version(base_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE design.environment_representation_revision (
    environment_representation_revision_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_id bigint NOT NULL,
    revision_number integer NOT NULL,
    revision_label text,
    alignment_fingerprint_schema text NOT NULL,
    alignment_fingerprint_sha256 char(64) NOT NULL,
    revision_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_by text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT environment_representation_revision_number_ck CHECK(revision_number>0),
    CONSTRAINT environment_representation_revision_hash_ck CHECK(
      alignment_fingerprint_schema='NAVDER_ALIGNMENT_V1' AND
      alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT environment_representation_revision_metadata_ck CHECK(jsonb_typeof(revision_metadata)='object'),
    CONSTRAINT environment_representation_revision_created_by_ck CHECK(btrim(created_by)<>''),
    CONSTRAINT environment_representation_revision_number_uq UNIQUE(environment_representation_id,revision_number),
    CONSTRAINT environment_representation_revision_version_id_uq UNIQUE(base_map_version_id,environment_representation_revision_id),
    CONSTRAINT environment_representation_revision_composite_uq UNIQUE(base_map_version_id,environment_representation_id,environment_representation_revision_id),
    CONSTRAINT environment_representation_revision_identity_fk FOREIGN KEY(base_map_version_id,environment_representation_id)
      REFERENCES design.environment_representation(base_map_version_id,environment_representation_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE FUNCTION design.guard_environment_representation_immutable()
RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
  IF TG_OP IN ('UPDATE','DELETE') THEN
    RAISE EXCEPTION '% is immutable; create a new identity or revision instead',TG_TABLE_NAME USING ERRCODE='restrict_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER environment_representation_immutable_guard
BEFORE UPDATE OR DELETE ON design.environment_representation
FOR EACH ROW EXECUTE FUNCTION design.guard_environment_representation_immutable();
CREATE TRIGGER environment_representation_revision_immutable_guard
BEFORE UPDATE OR DELETE ON design.environment_representation_revision
FOR EACH ROW EXECUTE FUNCTION design.guard_environment_representation_immutable();

CREATE FUNCTION design.validate_environment_representation_identity()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_status text; v_profile text;
BEGIN
  SELECT status,geospatial_profile_version INTO v_status,v_profile
    FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
  IF v_status NOT IN ('DRAFT','APPROVED') OR v_profile IS DISTINCT FROM 'NAVDER_GEOSPATIAL_V2' THEN
    RAISE EXCEPTION 'Environment representations require a DRAFT or APPROVED NAVDER_GEOSPATIAL_V2 Base Map Version' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER environment_representation_profile_guard
BEFORE INSERT ON design.environment_representation
FOR EACH ROW EXECUTE FUNCTION design.validate_environment_representation_identity();

CREATE FUNCTION design.validate_environment_representation_revision()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_status text; v_profile text; v_schema text; v_fingerprint text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('navder:bmv:'||NEW.base_map_version_id::text,0));
  SELECT status,geospatial_profile_version,alignment_fingerprint_schema,alignment_fingerprint_sha256
    INTO v_status,v_profile,v_schema,v_fingerprint
    FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
  IF v_status NOT IN ('DRAFT','APPROVED') OR v_profile IS DISTINCT FROM 'NAVDER_GEOSPATIAL_V2' THEN
    RAISE EXCEPTION 'Environment representation revisions require a DRAFT or APPROVED NAVDER_GEOSPATIAL_V2 Base Map Version' USING ERRCODE='check_violation';
  END IF;
  IF v_fingerprint IS NULL OR NEW.alignment_fingerprint_schema IS DISTINCT FROM v_schema
     OR NEW.alignment_fingerprint_sha256 IS DISTINCT FROM v_fingerprint THEN
    RAISE EXCEPTION 'Environment representation revision must pin the current Base Map Version alignment fingerprint' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER environment_representation_revision_profile_guard
BEFORE INSERT ON design.environment_representation_revision
FOR EACH ROW EXECUTE FUNCTION design.validate_environment_representation_revision();

-- Each row captures one independent input/source used by one representation
-- revision and the exact conversion of that input into the owning Base Map
-- Version's local ENU frame. Multiple rows permit a model assembled from several
-- datasets/CRSs. Dependencies and validation evidence are structured manifests.
-- dependency_manifest entries use {role,name,version,uri,sha256}; every
-- executable dependency must be pinned by version and checksum where available.
CREATE TABLE design.environment_representation_revision_source (
    representation_source_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    source_code text NOT NULL,
    source_role text NOT NULL,
    source_uri text NOT NULL,
    source_sha256 char(64) NOT NULL,
    source_format text NOT NULL,
    source_crs_definition jsonb NOT NULL,
    horizontal_unit text NOT NULL,
    vertical_unit text,
    height_convention text,
    source_coordinate_epoch numeric(12,6),
    target_alignment_fingerprint_sha256 char(64) NOT NULL,
    transformation_format text NOT NULL,
    transformation_definition text NOT NULL,
    transformation_sha256 char(64) NOT NULL,
    transformation_parameters jsonb NOT NULL DEFAULT '{}'::jsonb,
    software_name text NOT NULL,
    software_version text NOT NULL,
    dependency_manifest jsonb NOT NULL DEFAULT '[]'::jsonb,
    validation_evidence jsonb NOT NULL,
    created_by text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT env_rep_source_code_uq UNIQUE(environment_representation_revision_id,source_code),
    CONSTRAINT env_rep_source_revision_id_uq UNIQUE(base_map_version_id,environment_representation_revision_id,representation_source_id),
    CONSTRAINT env_rep_source_nonblank_ck CHECK(
      btrim(source_code)<>'' AND btrim(source_role)<>'' AND btrim(source_uri)<>'' AND
      btrim(source_format)<>'' AND btrim(horizontal_unit)<>'' AND
      btrim(transformation_format)<>'' AND btrim(transformation_definition)<>'' AND
      btrim(software_name)<>'' AND btrim(software_version)<>'' AND btrim(created_by)<>''),
    CONSTRAINT env_rep_source_hash_ck CHECK(
      source_sha256 ~ '^[0-9a-f]{64}$' AND target_alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$' AND
      transformation_sha256 ~ '^[0-9a-f]{64}$' AND
      encode(public.digest(convert_to(transformation_definition,'UTF8'),'sha256'),'hex')=transformation_sha256),
    CONSTRAINT env_rep_source_json_ck CHECK(
      jsonb_typeof(source_crs_definition)='object' AND
      jsonb_typeof(transformation_parameters)='object' AND
      jsonb_typeof(dependency_manifest)='array' AND
      jsonb_typeof(validation_evidence)='object' AND
      validation_evidence->>'result' IN ('PASS','FAIL','INDETERMINATE') AND
      nullif(btrim(validation_evidence->>'validator_name'),'') IS NOT NULL AND
      nullif(btrim(validation_evidence->>'validator_version'),'') IS NOT NULL AND
      nullif(btrim(validation_evidence->>'report_uri'),'') IS NOT NULL AND
      coalesce(validation_evidence->>'report_sha256','') ~ '^[0-9a-f]{64}$'),
    CONSTRAINT env_rep_source_epoch_ck CHECK(source_coordinate_epoch IS NULL OR source_coordinate_epoch NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)),
    CONSTRAINT env_rep_source_revision_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id)
      REFERENCES design.environment_representation_revision(base_map_version_id,environment_representation_revision_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX env_rep_source_revision_idx ON design.environment_representation_revision_source(base_map_version_id,environment_representation_revision_id,source_code);

CREATE FUNCTION design.validate_environment_representation_revision_source()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_status text; v_fingerprint char(64); v_profile text;
BEGIN
  SELECT status,geospatial_profile_version,alignment_fingerprint_sha256
    INTO v_status,v_profile,v_fingerprint
    FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
  IF v_status NOT IN ('DRAFT','APPROVED') OR v_profile IS DISTINCT FROM 'NAVDER_GEOSPATIAL_V2' THEN
    RAISE EXCEPTION 'Representation source lineage requires a DRAFT or APPROVED NAVDER_GEOSPATIAL_V2 Base Map Version' USING ERRCODE='check_violation';
  END IF;
  IF NEW.target_alignment_fingerprint_sha256 IS DISTINCT FROM v_fingerprint THEN
    RAISE EXCEPTION 'Representation source conversion must target the owning Base Map Version alignment fingerprint and ENU frame' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER env_rep_source_alignment_guard
BEFORE INSERT ON design.environment_representation_revision_source
FOR EACH ROW EXECUTE FUNCTION design.validate_environment_representation_revision_source();
CREATE TRIGGER env_rep_source_immutable_guard
BEFORE UPDATE OR DELETE ON design.environment_representation_revision_source
FOR EACH ROW EXECUTE FUNCTION design.guard_environment_representation_immutable();

-- -------------------- D. SPATIAL ASSETS / PROCESSING -------------------------
-- These are append-only records scoped to one immutable environment revision.
-- INSERT is allowed against DRAFT or APPROVED Base Map Versions; ARCHIVED versions
-- are closed. The binary itself remains external; checksums and evidence are stored.

CREATE TABLE design.base_map_version_spatial_asset (
    spatial_asset_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    parent_spatial_asset_id bigint,
    asset_type text NOT NULL,
    asset_name text NOT NULL,
    media_type text,
    file_format text NOT NULL,
    asset_uri text NOT NULL,
    binary_sha256 char(64) NOT NULL,
    file_size_bytes bigint,
    bounds_dimension smallint NOT NULL,
    min_east_m numeric(30,9) NOT NULL,
    min_north_m numeric(30,9) NOT NULL,
    min_up_m numeric(30,9),
    max_east_m numeric(30,9) NOT NULL,
    max_north_m numeric(30,9) NOT NULL,
    max_up_m numeric(30,9),
    alignment_fingerprint_schema text NOT NULL,
    alignment_fingerprint_sha256 char(64) NOT NULL,
    vertex_count bigint,
    triangle_count bigint,
    point_count bigint,
    raster_width bigint,
    raster_height bigint,
    raster_band_count integer,
    georeferencing_method text,
    processing_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_spatial_asset_type_ck CHECK(asset_type IN ('PHOTOGRAMMETRY_ORIGINAL','CLEANED_MESH','DECIMATED_MESH','RUNTIME_MESH','POINT_CLOUD','DSM','DTM','ORTHOMOSAIC','TERRAIN_MODEL','OTHER')),
    CONSTRAINT bmv_spatial_asset_name_ck CHECK(btrim(asset_name)<>'' AND btrim(asset_uri)<>'' AND btrim(file_format)<>''),
    CONSTRAINT bmv_spatial_asset_parent_required_ck CHECK(asset_type NOT IN ('CLEANED_MESH','DECIMATED_MESH','RUNTIME_MESH') OR parent_spatial_asset_id IS NOT NULL),
    CONSTRAINT bmv_spatial_asset_alignment_schema_ck CHECK(alignment_fingerprint_schema='NAVDER_ALIGNMENT_V1'),
    CONSTRAINT bmv_spatial_asset_hash_ck CHECK(binary_sha256 ~ '^[0-9a-f]{64}$' AND alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT bmv_spatial_asset_size_ck CHECK(file_size_bytes IS NULL OR file_size_bytes>=0),
    CONSTRAINT bmv_spatial_asset_dimension_ck CHECK(
      (asset_type='ORTHOMOSAIC' AND bounds_dimension=2) OR
      (asset_type IN ('PHOTOGRAMMETRY_ORIGINAL','CLEANED_MESH','DECIMATED_MESH','RUNTIME_MESH','POINT_CLOUD','DSM','DTM','TERRAIN_MODEL') AND bounds_dimension=3) OR
      (asset_type='OTHER' AND bounds_dimension IN (2,3))),
    CONSTRAINT bmv_spatial_asset_bounds_ck CHECK(
      min_east_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      min_north_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      max_east_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      max_north_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) AND
      (min_up_m IS NULL OR min_up_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) AND
      (max_up_m IS NULL OR max_up_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)) AND
      min_east_m<=max_east_m AND min_north_m<=max_north_m AND
      ((bounds_dimension=2 AND min_up_m IS NULL AND max_up_m IS NULL) OR
       (bounds_dimension=3 AND min_up_m IS NOT NULL AND max_up_m IS NOT NULL AND min_up_m<=max_up_m))),
    CONSTRAINT bmv_spatial_asset_counts_ck CHECK(
      (vertex_count IS NULL OR vertex_count>=0) AND (triangle_count IS NULL OR triangle_count>=0) AND
      (point_count IS NULL OR point_count>=0) AND (raster_width IS NULL OR raster_width>0) AND
      (raster_height IS NULL OR raster_height>0) AND (raster_band_count IS NULL OR raster_band_count>0)),
    CONSTRAINT bmv_spatial_asset_metadata_ck CHECK(jsonb_typeof(processing_metadata)='object'),
    CONSTRAINT bmv_spatial_asset_version_id_uq UNIQUE(base_map_version_id,spatial_asset_id),
    CONSTRAINT bmv_spatial_asset_revision_asset_uq UNIQUE(base_map_version_id,environment_representation_revision_id,spatial_asset_id),
    CONSTRAINT bmv_spatial_asset_bmv_fk FOREIGN KEY(base_map_version_id)
      REFERENCES design.base_map_version(base_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_spatial_asset_revision_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id)
      REFERENCES design.environment_representation_revision(base_map_version_id,environment_representation_revision_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_spatial_asset_parent_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,parent_spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
COMMENT ON COLUMN design.base_map_version_spatial_asset.min_east_m IS
'Canonical ENU bounds are computed by the trusted binary-inspection worker, not inferred from metadata. Mesh: transform every vertex into the Base Map ENU frame, then take coordinate minima/maxima. Point cloud: transform every accepted point after applying the recorded point-cloud transform, then take minima/maxima. Raster: use the four outer pixel-edge corners from the affine geotransform, transform each corner to ENU; for non-affine GCP/RPC sources, first orthorectify to an affine grid. A 2D orthomosaic records XY bounds and NULL Z bounds; elevation rasters record 3D Z bounds from their valid elevation cells. Numeric values are normalised to 9 decimal places in metres, half-away-from-zero, with negative zero normalised to zero. A derivative must preserve all applicable canonical bounds exactly. Surface deviation is a separate metric and cannot authorise any bounds change.';
COMMENT ON COLUMN design.base_map_version_spatial_asset.alignment_fingerprint_sha256 IS
'Canonical frame/alignment digest only; binary_sha256 identifies the exact file bytes and is not interchangeable with this value.';

CREATE INDEX bmv_spatial_asset_parent_idx ON design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,parent_spatial_asset_id);
CREATE INDEX bmv_spatial_asset_type_idx ON design.base_map_version_spatial_asset(base_map_version_id,asset_type);

CREATE TABLE design.base_map_version_spatial_asset_processing_run (
    processing_run_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    parent_spatial_asset_id bigint NOT NULL,
    output_spatial_asset_id bigint,
    processor_name text NOT NULL,
    processor_version text NOT NULL,
    configuration_sha256 char(64) NOT NULL,
    started_at timestamptz NOT NULL,
    completed_at timestamptz NOT NULL,
    processing_status text NOT NULL,
    report_uri text,
    report_sha256 char(64),
    provenance jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_processing_status_ck CHECK(processing_status IN ('SUCCEEDED','FAILED','INDETERMINATE')),
    CONSTRAINT bmv_processing_times_ck CHECK(completed_at>=started_at),
    CONSTRAINT bmv_processing_success_ck CHECK(processing_status<>'SUCCEEDED' OR (completed_at IS NOT NULL AND output_spatial_asset_id IS NOT NULL)),
    CONSTRAINT bmv_processing_hash_ck CHECK(configuration_sha256 ~ '^[0-9a-f]{64}$' AND (report_sha256 IS NULL OR report_sha256 ~ '^[0-9a-f]{64}$')),
    CONSTRAINT bmv_processing_report_pair_ck CHECK((report_uri IS NULL)=(report_sha256 IS NULL) AND (report_uri IS NULL OR btrim(report_uri)<>'')),
    CONSTRAINT bmv_processing_provenance_ck CHECK(jsonb_typeof(provenance)='object'),
    CONSTRAINT bmv_processing_name_ck CHECK(btrim(processor_name)<>'' AND btrim(processor_version)<>''),
    CONSTRAINT bmv_processing_run_version_id_uq UNIQUE(base_map_version_id,processing_run_id),
    CONSTRAINT bmv_processing_run_revision_uq UNIQUE(base_map_version_id,environment_representation_revision_id,processing_run_id),
    CONSTRAINT bmv_processing_parent_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,parent_spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_processing_output_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,output_spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE design.base_map_version_spatial_asset_validation (
    validation_report_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    processing_run_id bigint NOT NULL,
    parent_spatial_asset_id bigint NOT NULL,
    child_spatial_asset_id bigint NOT NULL,
    parent_bounds_dimension smallint NOT NULL,
    child_bounds_dimension smallint NOT NULL,
    parent_binary_sha256 char(64) NOT NULL,
    child_binary_sha256 char(64) NOT NULL,
    parent_alignment_fingerprint_sha256 char(64) NOT NULL,
    child_alignment_fingerprint_sha256 char(64) NOT NULL,
    parent_min_east_m numeric(30,9) NOT NULL,
    parent_min_north_m numeric(30,9) NOT NULL,
    parent_min_up_m numeric(30,9),
    parent_max_east_m numeric(30,9) NOT NULL,
    parent_max_north_m numeric(30,9) NOT NULL,
    parent_max_up_m numeric(30,9),
    child_min_east_m numeric(30,9) NOT NULL,
    child_min_north_m numeric(30,9) NOT NULL,
    child_min_up_m numeric(30,9),
    child_max_east_m numeric(30,9) NOT NULL,
    child_max_north_m numeric(30,9) NOT NULL,
    child_max_up_m numeric(30,9),
    parent_vertex_count bigint,
    child_vertex_count bigint,
    parent_triangle_count bigint,
    child_triangle_count bigint,
    measured_surface_deviation_m numeric(20,9),
    declared_surface_tolerance_m numeric(20,9),
    scale_check_pass boolean NOT NULL,
    bounds_check_pass boolean NOT NULL,
    alignment_check_pass boolean NOT NULL,
    geometry_check_pass boolean NOT NULL,
    validation_result text NOT NULL,
    validator_name text NOT NULL,
    validator_version text NOT NULL,
    report_uri text NOT NULL,
    report_sha256 char(64) NOT NULL,
    validation_metadata jsonb NOT NULL,
    validated_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT bmv_validation_result_ck CHECK(validation_result IN ('PASS','FAIL','INDETERMINATE')),
    CONSTRAINT bmv_validation_hash_ck CHECK(
      parent_binary_sha256 ~ '^[0-9a-f]{64}$' AND child_binary_sha256 ~ '^[0-9a-f]{64}$' AND
      parent_alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$' AND child_alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$' AND
      report_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT bmv_validation_tolerance_ck CHECK(
      (measured_surface_deviation_m IS NULL OR (measured_surface_deviation_m>=0 AND measured_surface_deviation_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND
      (declared_surface_tolerance_m IS NULL OR (declared_surface_tolerance_m>=0 AND declared_surface_tolerance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))) AND
      ((measured_surface_deviation_m IS NULL)=(declared_surface_tolerance_m IS NULL))),
    CONSTRAINT bmv_validation_metadata_ck CHECK(jsonb_typeof(validation_metadata)='object'),
    CONSTRAINT bmv_validation_report_fields_ck CHECK(btrim(validator_name)<>'' AND btrim(validator_version)<>'' AND btrim(report_uri)<>''),
    CONSTRAINT bmv_validation_pass_evidence_ck CHECK(
      validation_result<>'PASS' OR
      (parent_bounds_dimension=child_bounds_dimension AND parent_bounds_dimension IN (2,3) AND
       scale_check_pass AND bounds_check_pass AND alignment_check_pass AND geometry_check_pass AND
       parent_alignment_fingerprint_sha256=child_alignment_fingerprint_sha256 AND
       parent_min_east_m=child_min_east_m AND parent_min_north_m=child_min_north_m AND
       parent_max_east_m=child_max_east_m AND parent_max_north_m=child_max_north_m AND
       parent_min_up_m IS NOT DISTINCT FROM child_min_up_m AND parent_max_up_m IS NOT DISTINCT FROM child_max_up_m AND
       (measured_surface_deviation_m IS NULL OR (declared_surface_tolerance_m IS NOT NULL AND measured_surface_deviation_m<=declared_surface_tolerance_m)))),
    CONSTRAINT bmv_validation_report_version_id_uq UNIQUE(base_map_version_id,validation_report_id),
    CONSTRAINT bmv_validation_report_revision_uq UNIQUE(base_map_version_id,environment_representation_revision_id,validation_report_id),
    CONSTRAINT bmv_validation_run_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,processing_run_id)
      REFERENCES design.base_map_version_spatial_asset_processing_run(base_map_version_id,environment_representation_revision_id,processing_run_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_validation_parent_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,parent_spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_validation_child_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,child_spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX bmv_validation_child_idx ON design.base_map_version_spatial_asset_validation(base_map_version_id,environment_representation_revision_id,child_spatial_asset_id,validated_at DESC);

CREATE TABLE design.base_map_version_spatial_asset_runtime_approval (
    runtime_approval_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    spatial_asset_id bigint NOT NULL,
    validation_report_id bigint NOT NULL,
    runtime_target text NOT NULL,
    approved_binary_sha256 char(64) NOT NULL,
    approved_alignment_fingerprint_sha256 char(64) NOT NULL,
    approved_at timestamptz NOT NULL DEFAULT now(),
    approved_by text NOT NULL,
    CONSTRAINT bmv_runtime_approval_hash_ck CHECK(approved_binary_sha256 ~ '^[0-9a-f]{64}$' AND approved_alignment_fingerprint_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT bmv_runtime_approval_target_ck CHECK(btrim(runtime_target)<>'' AND btrim(approved_by)<>''),
    CONSTRAINT bmv_runtime_approval_revision_approval_uq UNIQUE(base_map_version_id,environment_representation_revision_id,runtime_approval_id),
    CONSTRAINT bmv_runtime_approval_asset_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,spatial_asset_id)
      REFERENCES design.base_map_version_spatial_asset(base_map_version_id,environment_representation_revision_id,spatial_asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT bmv_runtime_approval_report_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,validation_report_id)
      REFERENCES design.base_map_version_spatial_asset_validation(base_map_version_id,environment_representation_revision_id,validation_report_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

-- A runtime publication pins the navigation version and environment revision
-- together. A publication can contain multiple approved runtime assets (for
-- example, mesh plus textures); each asset approval must target the same runtime.
-- Lifecycle: Studio first saves/authorises the Event Map Version and moves it
-- to APPROVED. Generate Map then builds and validates the runtime manifest/assets
-- and inserts this immutable publication pin. Only after that record and its
-- approved asset set exist may Studio transition the Event Map Version to
-- PUBLISHED. PUBLISHED therefore means a deployable runtime snapshot exists;
-- it is not merely an authoring approval. Activation/deployment to attendees
-- remains a separate operation and is not performed by this migration.
CREATE TABLE design.event_map_version_runtime_publication (
    runtime_publication_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    event_map_id bigint NOT NULL,
    event_map_version_id bigint NOT NULL,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    runtime_target text NOT NULL,
    publication_sequence integer NOT NULL,
    manifest_uri text NOT NULL,
    manifest_sha256 char(64) NOT NULL,
    published_at timestamptz NOT NULL DEFAULT now(),
    published_by text NOT NULL,
    CONSTRAINT emv_runtime_publication_sequence_ck CHECK(publication_sequence>0),
    CONSTRAINT emv_runtime_publication_fields_ck CHECK(btrim(runtime_target)<>'' AND btrim(manifest_uri)<>'' AND btrim(published_by)<>''),
    CONSTRAINT emv_runtime_publication_hash_ck CHECK(manifest_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT emv_runtime_publication_target_sequence_uq UNIQUE(event_map_version_id,runtime_target,publication_sequence),
    CONSTRAINT emv_runtime_publication_revision_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id)
      REFERENCES design.environment_representation_revision(base_map_version_id,environment_representation_revision_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT emv_runtime_publication_event_map_version_fk FOREIGN KEY(event_map_id,event_map_version_id)
      REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT emv_runtime_publication_revision_id_uq UNIQUE(runtime_publication_id,base_map_version_id,environment_representation_revision_id)
);

CREATE TABLE design.event_map_version_runtime_publication_asset (
    runtime_publication_id bigint NOT NULL,
    base_map_version_id bigint NOT NULL,
    environment_representation_revision_id bigint NOT NULL,
    runtime_approval_id bigint NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(runtime_publication_id,runtime_approval_id),
    CONSTRAINT emv_runtime_publication_asset_publication_fk FOREIGN KEY(runtime_publication_id,base_map_version_id,environment_representation_revision_id)
      REFERENCES design.event_map_version_runtime_publication(runtime_publication_id,base_map_version_id,environment_representation_revision_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT emv_runtime_publication_asset_approval_fk FOREIGN KEY(base_map_version_id,environment_representation_revision_id,runtime_approval_id)
      REFERENCES design.base_map_version_spatial_asset_runtime_approval(base_map_version_id,environment_representation_revision_id,runtime_approval_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

-- Geospatial reference metadata and transformation children are editable only
-- while the BMV is DRAFT and before any representation revision is created. Once
-- a revision exists, the alignment inputs are frozen to protect its fingerprint.
-- If later survey evidence shows that an approved reference is wrong, do not
-- update that Base Map Version. Create a successor Base Map Version with the
-- corrected survey/reference provenance and a new alignment fingerprint. Keep
-- the superseded version and all of its approvals/assets/publications immutable.
-- Where the local ENU frame itself is unchanged, existing navigation geometry
-- and component identities remain reusable; create a new Event Map Version
-- snapshot against the successor Base Map Version using those stable identities.
-- If the ENU frame changes, explicitly transform and validate navigation geometry
-- before it is approved against the successor Base Map Version.
CREATE FUNCTION design.guard_bmv_reference_child_draft_append_only()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_status text; v_id bigint;
BEGIN
  IF TG_OP='DELETE' THEN
    v_id := OLD.base_map_version_id;
  ELSE
    v_id := NEW.base_map_version_id;
  END IF;
  SELECT status INTO v_status FROM design.base_map_version WHERE base_map_version_id=v_id FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended('navder:bmv:'||v_id::text,0));
  IF TG_OP='UPDATE' AND NEW.base_map_version_id IS DISTINCT FROM OLD.base_map_version_id THEN
    RAISE EXCEPTION 'A Base Map Version reference child cannot be reassigned to another version' USING ERRCODE='check_violation';
  END IF;
  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION '% metadata is immutable once Base Map Version % is approved or archived',TG_TABLE_NAME,v_id USING ERRCODE='restrict_violation';
  END IF;
  IF EXISTS (SELECT 1 FROM design.environment_representation_revision r WHERE r.base_map_version_id=v_id)
     OR EXISTS (SELECT 1 FROM design.base_map_version_spatial_asset a WHERE a.base_map_version_id=v_id) THEN
    RAISE EXCEPTION '% metadata is frozen after the first environment representation revision is created for Base Map Version %',TG_TABLE_NAME,v_id USING ERRCODE='restrict_violation';
  END IF;
  UPDATE design.base_map_version
     SET alignment_fingerprint_schema=NULL,
         alignment_fingerprint_payload=NULL,
         alignment_fingerprint_sha256=NULL
   WHERE base_map_version_id=v_id;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$fn$;

DO $triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'base_map_version_transform_pipeline','base_map_version_transform_operation',
    'base_map_version_transform_resource','base_map_version_transform_operation_resource',
    'base_map_version_control_point'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE OR DELETE ON design.%I FOR EACH ROW EXECUTE FUNCTION design.guard_bmv_reference_child_draft_append_only()',t||'_draft_append_only_guard',t);
  END LOOP;
END;
$triggers$;

-- All spatial processing records are append-only. They can be appended while
-- the BMV is DRAFT or APPROVED; ARCHIVED is intentionally disallowed.
CREATE FUNCTION design.guard_bmv_spatial_append_only()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_status text; v_bmv bigint;
BEGIN
  IF TG_OP<>'INSERT' THEN
    RAISE EXCEPTION '% is append-only; UPDATE/DELETE are prohibited',TG_TABLE_NAME USING ERRCODE='restrict_violation';
  END IF;
  v_bmv:=NEW.base_map_version_id;
  PERFORM pg_advisory_xact_lock(hashtextextended('navder:bmv:'||v_bmv::text,0));
  SELECT status INTO v_status FROM design.base_map_version WHERE base_map_version_id=v_bmv;
  IF v_status NOT IN ('DRAFT','APPROVED') THEN
    RAISE EXCEPTION 'Geospatial evidence and runtime publication records may only be appended to DRAFT or APPROVED Base Map Versions (%, status %)',v_bmv,v_status USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
DO $triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['base_map_version_spatial_asset','base_map_version_spatial_asset_processing_run','base_map_version_spatial_asset_validation','base_map_version_spatial_asset_runtime_approval','event_map_version_runtime_publication','event_map_version_runtime_publication_asset'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE OR DELETE ON design.%I FOR EACH ROW EXECUTE FUNCTION design.guard_bmv_spatial_append_only()',t||'_append_only_guard',t);
  END LOOP;
END;
$triggers$;

CREATE FUNCTION design.validate_spatial_asset_registration()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_fp text; v_status text; v_revision_fp text; v_parent design.base_map_version_spatial_asset%ROWTYPE;
BEGIN
  SELECT status,alignment_fingerprint_sha256 INTO v_status,v_fp FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
  SELECT alignment_fingerprint_sha256 INTO v_revision_fp
    FROM design.environment_representation_revision
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Spatial asset must belong to an existing environment representation revision in this Base Map Version' USING ERRCODE='foreign_key_violation';
  END IF;
  IF v_status NOT IN ('DRAFT','APPROVED') THEN
    RAISE EXCEPTION 'Spatial asset registration requires a DRAFT or APPROVED Base Map Version' USING ERRCODE='check_violation';
  END IF;
  IF NEW.alignment_fingerprint_schema<>'NAVDER_ALIGNMENT_V1'
     OR NEW.alignment_fingerprint_sha256 IS DISTINCT FROM v_fp
     OR NEW.alignment_fingerprint_sha256 IS DISTINCT FROM v_revision_fp THEN
    RAISE EXCEPTION 'Spatial asset alignment fingerprint must match both its Base Map Version and its environment representation revision' USING ERRCODE='check_violation';
  END IF;
  IF NEW.parent_spatial_asset_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM design.base_map_version_spatial_asset
      WHERE base_map_version_id=NEW.base_map_version_id
        AND environment_representation_revision_id=NEW.environment_representation_revision_id
        AND spatial_asset_id=NEW.parent_spatial_asset_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Immediate parent asset must exist in the same environment representation revision' USING ERRCODE='foreign_key_violation'; END IF;
    IF NEW.bounds_dimension<>v_parent.bounds_dimension OR
       NEW.min_east_m<>v_parent.min_east_m OR NEW.min_north_m<>v_parent.min_north_m OR
       NEW.max_east_m<>v_parent.max_east_m OR NEW.max_north_m<>v_parent.max_north_m OR
       NEW.min_up_m IS DISTINCT FROM v_parent.min_up_m OR NEW.max_up_m IS DISTINCT FROM v_parent.max_up_m THEN
      RAISE EXCEPTION 'Derivative asset must preserve exact canonical ENU bounds of its immediate parent' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER bmv_spatial_asset_alignment_guard
BEFORE INSERT ON design.base_map_version_spatial_asset
FOR EACH ROW EXECUTE FUNCTION design.validate_spatial_asset_registration();

CREATE FUNCTION design.validate_spatial_processing_run()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE c design.base_map_version_spatial_asset%ROWTYPE;
BEGIN
  IF NEW.output_spatial_asset_id IS NOT NULL THEN
    SELECT * INTO c FROM design.base_map_version_spatial_asset
     WHERE base_map_version_id=NEW.base_map_version_id
       AND environment_representation_revision_id=NEW.environment_representation_revision_id
       AND spatial_asset_id=NEW.output_spatial_asset_id;
    IF c.parent_spatial_asset_id IS DISTINCT FROM NEW.parent_spatial_asset_id THEN
      RAISE EXCEPTION 'Processing run output asset must record this run parent as its immediate lineage parent' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER bmv_processing_run_lineage_guard BEFORE INSERT ON design.base_map_version_spatial_asset_processing_run
FOR EACH ROW EXECUTE FUNCTION design.validate_spatial_processing_run();

CREATE FUNCTION design.validate_spatial_validation_report()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE
  p design.base_map_version_spatial_asset%ROWTYPE;
  c design.base_map_version_spatial_asset%ROWTYPE;
  r design.base_map_version_spatial_asset_processing_run%ROWTYPE;
BEGIN
  SELECT * INTO p FROM design.base_map_version_spatial_asset
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id
     AND spatial_asset_id=NEW.parent_spatial_asset_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Validation report parent asset does not exist in this environment representation revision' USING ERRCODE='foreign_key_violation';
  END IF;
  SELECT * INTO c FROM design.base_map_version_spatial_asset
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id
     AND spatial_asset_id=NEW.child_spatial_asset_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Validation report child asset does not exist in this environment representation revision' USING ERRCODE='foreign_key_violation';
  END IF;
  SELECT * INTO r FROM design.base_map_version_spatial_asset_processing_run
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id
     AND processing_run_id=NEW.processing_run_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Validation report processing run does not exist in this environment representation revision' USING ERRCODE='foreign_key_violation';
  END IF;
  IF r.processing_status<>'SUCCEEDED'
     OR r.parent_spatial_asset_id<>NEW.parent_spatial_asset_id
     OR r.output_spatial_asset_id IS DISTINCT FROM NEW.child_spatial_asset_id THEN
    RAISE EXCEPTION 'Validation report must reference a SUCCEEDED processing run with the same parent and child assets' USING ERRCODE='check_violation';
  END IF;
  IF c.parent_spatial_asset_id IS DISTINCT FROM NEW.parent_spatial_asset_id THEN
    RAISE EXCEPTION 'Validation child asset must record the report parent as its immediate lineage parent' USING ERRCODE='check_violation';
  END IF;
  IF NEW.parent_bounds_dimension<>p.bounds_dimension OR NEW.child_bounds_dimension<>c.bounds_dimension OR
     NEW.parent_binary_sha256<>p.binary_sha256 OR NEW.child_binary_sha256<>c.binary_sha256 OR
     NEW.parent_alignment_fingerprint_sha256<>p.alignment_fingerprint_sha256 OR NEW.child_alignment_fingerprint_sha256<>c.alignment_fingerprint_sha256 OR
     NEW.parent_min_east_m<>p.min_east_m OR NEW.parent_min_north_m<>p.min_north_m OR NEW.parent_min_up_m IS DISTINCT FROM p.min_up_m OR
     NEW.parent_max_east_m<>p.max_east_m OR NEW.parent_max_north_m<>p.max_north_m OR NEW.parent_max_up_m IS DISTINCT FROM p.max_up_m OR
     NEW.child_min_east_m<>c.min_east_m OR NEW.child_min_north_m<>c.min_north_m OR NEW.child_min_up_m IS DISTINCT FROM c.min_up_m OR
     NEW.child_max_east_m<>c.max_east_m OR NEW.child_max_north_m<>c.max_north_m OR NEW.child_max_up_m IS DISTINCT FROM c.max_up_m THEN
    RAISE EXCEPTION 'Validation report evidence does not match registered asset metadata' USING ERRCODE='check_violation';
  END IF;
  IF NEW.validation_result='PASS' AND
     (p.min_east_m<>c.min_east_m OR p.min_north_m<>c.min_north_m OR p.min_up_m IS DISTINCT FROM c.min_up_m OR
      p.max_east_m<>c.max_east_m OR p.max_north_m<>c.max_north_m OR p.max_up_m IS DISTINCT FROM c.max_up_m OR
      p.alignment_fingerprint_sha256<>c.alignment_fingerprint_sha256) THEN
    RAISE EXCEPTION 'PASS requires exact parent/child ENU bounds and alignment fingerprint equality' USING ERRCODE='check_violation';
  END IF;
  IF NEW.validation_result='PASS' AND c.asset_type IN ('CLEANED_MESH','DECIMATED_MESH','RUNTIME_MESH')
     AND (NEW.measured_surface_deviation_m IS NULL OR NEW.declared_surface_tolerance_m IS NULL) THEN
    RAISE EXCEPTION 'PASS for a mesh derivative requires measured surface deviation and declared tolerance' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER bmv_spatial_validation_evidence_guard
BEFORE INSERT ON design.base_map_version_spatial_asset_validation
FOR EACH ROW EXECUTE FUNCTION design.validate_spatial_validation_report();

CREATE FUNCTION design.validate_runtime_asset_approval()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE a design.base_map_version_spatial_asset%ROWTYPE; v design.base_map_version_spatial_asset_validation%ROWTYPE;
BEGIN
  SELECT * INTO a FROM design.base_map_version_spatial_asset
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id
     AND spatial_asset_id=NEW.spatial_asset_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Runtime approval asset does not exist' USING ERRCODE='foreign_key_violation'; END IF;
  SELECT * INTO v FROM design.base_map_version_spatial_asset_validation
   WHERE base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id
     AND validation_report_id=NEW.validation_report_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Runtime approval validation report does not exist' USING ERRCODE='foreign_key_violation'; END IF;
  IF NOT EXISTS (
       SELECT 1 FROM design.environment_representation_revision_source src
       WHERE src.base_map_version_id=NEW.base_map_version_id
         AND src.environment_representation_revision_id=NEW.environment_representation_revision_id
     ) OR EXISTS (
       SELECT 1 FROM design.environment_representation_revision_source src
       WHERE src.base_map_version_id=NEW.base_map_version_id
         AND src.environment_representation_revision_id=NEW.environment_representation_revision_id
         AND src.validation_evidence->>'result'<>'PASS'
     ) THEN
    RAISE EXCEPTION 'Runtime approval requires source-to-ENU conversion records for the revision and PASS validation evidence for every recorded source' USING ERRCODE='check_violation';
  END IF;
  IF v.validation_result<>'PASS' OR v.child_spatial_asset_id<>NEW.spatial_asset_id OR
     a.binary_sha256<>NEW.approved_binary_sha256 OR a.alignment_fingerprint_sha256<>NEW.approved_alignment_fingerprint_sha256 THEN
    RAISE EXCEPTION 'Runtime approval requires a matching PASS report and current asset checksums/fingerprint' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER bmv_runtime_approval_guard
BEFORE INSERT ON design.base_map_version_spatial_asset_runtime_approval
FOR EACH ROW EXECUTE FUNCTION design.validate_runtime_asset_approval();


CREATE FUNCTION design.validate_bmv_profile_and_freeze()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE n integer; v_needs_approval boolean; v_has_assets boolean; v_alignment_inputs_changed boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('navder:bmv:'||NEW.base_map_version_id::text,0));
  IF TG_OP='INSERT' THEN
    v_needs_approval := NEW.status='APPROVED';
  ELSE
    SELECT
      EXISTS (SELECT 1 FROM design.environment_representation_revision r WHERE r.base_map_version_id=NEW.base_map_version_id)
      OR EXISTS (SELECT 1 FROM design.base_map_version_spatial_asset a WHERE a.base_map_version_id=NEW.base_map_version_id)
      INTO v_has_assets;
    v_alignment_inputs_changed :=
       NEW.base_map_id IS DISTINCT FROM OLD.base_map_id OR
       NEW.version_number IS DISTINCT FROM OLD.version_number OR
       NEW.vertical_datum IS DISTINCT FROM OLD.vertical_datum OR
       NEW.horizontal_srid IS DISTINCT FROM OLD.horizontal_srid OR
       NEW.vertical_unit IS DISTINCT FROM OLD.vertical_unit OR
       NEW.survey_reference IS DISTINCT FROM OLD.survey_reference OR
       NEW.source_asset_uri IS DISTINCT FROM OLD.source_asset_uri OR
       NEW.surveyed_at IS DISTINCT FROM OLD.surveyed_at OR
       ST_AsEWKB(NEW.coordinate_origin) IS DISTINCT FROM ST_AsEWKB(OLD.coordinate_origin) OR
       NEW.local_coordinate_system IS DISTINCT FROM OLD.local_coordinate_system OR
       NEW.local_to_geographic_transform IS DISTINCT FROM OLD.local_to_geographic_transform OR
       NEW.geospatial_profile_version IS DISTINCT FROM OLD.geospatial_profile_version OR
       NEW.absolute_vertical_reference_status IS DISTINCT FROM OLD.absolute_vertical_reference_status OR
       NEW.source_horizontal_crs IS DISTINCT FROM OLD.source_horizontal_crs OR
       NEW.source_vertical_crs IS DISTINCT FROM OLD.source_vertical_crs OR
       NEW.source_height_convention IS DISTINCT FROM OLD.source_height_convention OR
       NEW.source_horizontal_unit IS DISTINCT FROM OLD.source_horizontal_unit OR
       NEW.source_vertical_unit IS DISTINCT FROM OLD.source_vertical_unit OR
       NEW.source_coordinate_epoch IS DISTINCT FROM OLD.source_coordinate_epoch OR
       NEW.local_frame_definition IS DISTINCT FROM OLD.local_frame_definition OR
       NEW.horizontal_accuracy_status IS DISTINCT FROM OLD.horizontal_accuracy_status OR
       NEW.horizontal_accuracy_m IS DISTINCT FROM OLD.horizontal_accuracy_m OR
       NEW.vertical_accuracy_status IS DISTINCT FROM OLD.vertical_accuracy_status OR
       NEW.vertical_accuracy_m IS DISTINCT FROM OLD.vertical_accuracy_m OR
       NEW.survey_control_summary IS DISTINCT FROM OLD.survey_control_summary OR
       NEW.survey_provenance IS DISTINCT FROM OLD.survey_provenance OR
       ST_AsEWKB(NEW.local_frame_origin) IS DISTINCT FROM ST_AsEWKB(OLD.local_frame_origin) OR
       NEW.ellipsoidal_origin_height_m IS DISTINCT FROM OLD.ellipsoidal_origin_height_m OR
       NEW.ellipsoidal_origin_height_provenance IS DISTINCT FROM OLD.ellipsoidal_origin_height_provenance;
    IF v_has_assets AND (v_alignment_inputs_changed OR
       NEW.alignment_fingerprint_schema IS DISTINCT FROM OLD.alignment_fingerprint_schema OR
       NEW.alignment_fingerprint_payload IS DISTINCT FROM OLD.alignment_fingerprint_payload OR
       NEW.alignment_fingerprint_sha256 IS DISTINCT FROM OLD.alignment_fingerprint_sha256) THEN
      RAISE EXCEPTION 'Survey, frame and alignment metadata are frozen after the first environment representation revision is created for Base Map Version %',NEW.base_map_version_id USING ERRCODE='restrict_violation';
    END IF;
    IF NOT v_has_assets AND v_alignment_inputs_changed THEN
      NEW.alignment_fingerprint_schema := NULL;
      NEW.alignment_fingerprint_payload := NULL;
      NEW.alignment_fingerprint_sha256 := NULL;
    END IF;
    v_needs_approval := NEW.status='APPROVED' AND OLD.status IS DISTINCT FROM 'APPROVED';
  END IF;

  IF v_needs_approval THEN
    IF NEW.geospatial_profile_version IS DISTINCT FROM 'NAVDER_GEOSPATIAL_V2'
       OR NEW.absolute_vertical_reference_status IS NULL
       OR NEW.source_horizontal_crs IS NULL
       OR NEW.source_vertical_crs IS NULL
       OR NEW.source_height_convention IS NULL OR btrim(NEW.source_height_convention)=''
       OR NEW.source_horizontal_unit IS NULL OR btrim(NEW.source_horizontal_unit)=''
       OR NEW.source_vertical_unit IS NULL OR btrim(NEW.source_vertical_unit)=''
       OR NEW.local_frame_definition IS NULL
       OR NEW.local_frame_origin IS NULL
       OR ST_SRID(NEW.local_frame_origin)<>4326
       OR ST_NDims(NEW.local_frame_origin)<>2
       OR NEW.horizontal_accuracy_status IS NULL
       OR NEW.vertical_accuracy_status IS NULL
       OR NEW.survey_control_summary IS NULL
       OR NEW.survey_provenance IS NULL
       OR NEW.alignment_fingerprint_payload IS NULL
       OR NEW.alignment_fingerprint_sha256 IS NULL THEN
      RAISE EXCEPTION 'Base Map Version % lacks required NAVDER_GEOSPATIAL_V2 metadata',NEW.base_map_version_id USING ERRCODE='check_violation';
    END IF;
    SELECT count(*) INTO n FROM design.base_map_version_transform_pipeline
      WHERE base_map_version_id=NEW.base_map_version_id
        AND pipeline_type IN ('SOURCE_TO_ENU','ENU_TO_SOURCE','ENU_TO_WGS84_3D','WGS84_3D_TO_ENU');
    IF n<>4 THEN
      RAISE EXCEPTION 'Base Map Version % requires all four transformation pipelines',NEW.base_map_version_id USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.base_map_version_transform_pipeline p
      WHERE p.base_map_version_id=NEW.base_map_version_id
        AND NOT EXISTS (SELECT 1 FROM design.base_map_version_transform_operation o WHERE o.transform_pipeline_id=p.transform_pipeline_id)
    ) THEN
      RAISE EXCEPTION 'Every required transformation pipeline must contain at least one operation stage' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.base_map_version_transform_pipeline p
      WHERE p.base_map_version_id=NEW.base_map_version_id
        AND (p.approved_at IS NULL OR p.pipeline_status NOT IN ('READY','UNAVAILABLE'))
    ) THEN
      RAISE EXCEPTION 'Every required transformation pipeline must have an explicit READY or UNAVAILABLE decision and approval timestamp' USING ERRCODE='check_violation';
    END IF;
    IF (SELECT pipeline_status FROM design.base_map_version_transform_pipeline WHERE base_map_version_id=NEW.base_map_version_id AND pipeline_type='SOURCE_TO_ENU') IS DISTINCT FROM 'READY'
       OR (SELECT pipeline_status FROM design.base_map_version_transform_pipeline WHERE base_map_version_id=NEW.base_map_version_id AND pipeline_type='ENU_TO_SOURCE') IS DISTINCT FROM 'READY' THEN
      RAISE EXCEPTION 'Both source-survey transformation directions must be READY for Base Map Version approval' USING ERRCODE='check_violation';
    END IF;
    IF (SELECT pipeline_status FROM design.base_map_version_transform_pipeline WHERE base_map_version_id=NEW.base_map_version_id AND pipeline_type='ENU_TO_WGS84_3D')
       IS DISTINCT FROM
       (SELECT pipeline_status FROM design.base_map_version_transform_pipeline WHERE base_map_version_id=NEW.base_map_version_id AND pipeline_type='WGS84_3D_TO_ENU') THEN
      RAISE EXCEPTION 'The two attendee-facing WGS84 3D pipelines must have matching READY/UNAVAILABLE status' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.base_map_version_transform_pipeline p
      WHERE p.base_map_version_id=NEW.base_map_version_id
        AND p.pipeline_type IN ('ENU_TO_WGS84_3D','WGS84_3D_TO_ENU')
        AND p.pipeline_status='READY'
        AND NEW.ellipsoidal_origin_height_m IS NULL
    ) THEN
      RAISE EXCEPTION 'WGS84 3D attendee transformation cannot be READY without a provenance-backed ellipsoidal origin height' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.base_map_version_transform_pipeline p
      WHERE p.base_map_version_id=NEW.base_map_version_id AND p.pipeline_status='READY'
        AND EXISTS (
          SELECT 1 FROM design.base_map_version_transform_operation o
          WHERE o.transform_pipeline_id=p.transform_pipeline_id
          GROUP BY o.transform_pipeline_id
          HAVING min(o.stage_no)<>1 OR max(o.stage_no)<>count(*)
        )
    ) THEN
      RAISE EXCEPTION 'READY transformation stages must be contiguous and start at 1' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.environment_representation_revision r
      WHERE r.base_map_version_id=NEW.base_map_version_id
        AND (r.alignment_fingerprint_schema IS DISTINCT FROM NEW.alignment_fingerprint_schema
             OR r.alignment_fingerprint_sha256 IS DISTINCT FROM NEW.alignment_fingerprint_sha256)
    ) OR EXISTS (
      SELECT 1 FROM design.base_map_version_spatial_asset a
      WHERE a.base_map_version_id=NEW.base_map_version_id
        AND (a.alignment_fingerprint_schema IS DISTINCT FROM NEW.alignment_fingerprint_schema
             OR a.alignment_fingerprint_sha256 IS DISTINCT FROM NEW.alignment_fingerprint_sha256)
    ) THEN
      RAISE EXCEPTION 'Existing environment representation revisions or spatial assets do not match the final alignment fingerprint; the Base Map Version cannot be approved' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER zzz_bmv_profile_approval_guard
BEFORE INSERT OR UPDATE ON design.base_map_version
FOR EACH ROW EXECUTE FUNCTION design.validate_bmv_profile_and_freeze();


-- ----------------------- E. EVENT MAP GEOMETRY -------------------------------
ALTER TABLE design.event_map_version ADD COLUMN geometry_contract_version text;
ALTER TABLE design.event_map_version ADD CONSTRAINT event_map_version_geometry_contract_ck
  CHECK(geometry_contract_version IS NULL OR geometry_contract_version='NAVDER_ENU_3D_V1');

CREATE FUNCTION design.set_event_map_geometry_contract()
RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.geometry_contract_version IS NULL THEN NEW.geometry_contract_version:='NAVDER_ENU_3D_V1'; END IF;
    IF NEW.geometry_contract_version='NAVDER_ENU_3D_V1' AND NOT EXISTS (SELECT 1 FROM design.base_map_version b WHERE b.base_map_version_id=NEW.base_map_version_id AND b.status='APPROVED' AND b.geospatial_profile_version='NAVDER_GEOSPATIAL_V2' AND b.alignment_fingerprint_sha256 IS NOT NULL) THEN
      RAISE EXCEPTION 'New ENU Event Map Versions require an approved NAVDER_GEOSPATIAL_V2 Base Map Version with alignment fingerprint' USING ERRCODE='check_violation';
    END IF;
  ELSIF NEW.geometry_contract_version IS DISTINCT FROM OLD.geometry_contract_version THEN
    RAISE EXCEPTION 'Geometry contract is immutable; create a new Event Map Version' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER event_map_geometry_contract_guard
BEFORE INSERT OR UPDATE OF geometry_contract_version ON design.event_map_version
FOR EACH ROW EXECUTE FUNCTION design.set_event_map_geometry_contract();

-- Preserve the existing WGS84 geometry values and existing indexes/FKs.
ALTER TABLE design.junction RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.junction ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.junction ADD COLUMN geometry public.geometry(PointZ,0);
ALTER TABLE design.path_segment RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.path_segment ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.path_segment ADD COLUMN geometry public.geometry(LineStringZ,0);
ALTER TABLE design.path_connector RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.path_connector ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.path_connector ADD COLUMN geometry public.geometry(PointZ,0);
ALTER TABLE design.poi RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.poi ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.poi ADD COLUMN geometry public.geometry(PointZ,0);
ALTER TABLE design.terminus RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.terminus ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.terminus ADD COLUMN geometry public.geometry(PointZ,0);
ALTER TABLE design.zone RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.zone ADD COLUMN geometry public.geometry(PolygonZ,0);
ALTER TABLE design.zone_connector RENAME COLUMN geometry TO geographic_geometry;
ALTER TABLE design.zone_connector ALTER COLUMN geographic_geometry DROP NOT NULL;
ALTER TABLE design.zone_connector ADD COLUMN geometry public.geometry(PointZ,0);

CREATE INDEX junction_geometry_enu_gix ON design.junction USING gist(geometry);
CREATE INDEX path_segment_geometry_enu_gix ON design.path_segment USING gist(geometry);
CREATE INDEX path_connector_geometry_enu_gix ON design.path_connector USING gist(geometry);
CREATE INDEX poi_geometry_enu_gix ON design.poi USING gist(geometry);
CREATE INDEX terminus_geometry_enu_gix ON design.terminus USING gist(geometry);
CREATE INDEX zone_geometry_enu_gix ON design.zone USING gist(geometry);
CREATE INDEX zone_connector_geometry_enu_gix ON design.zone_connector USING gist(geometry);

COMMENT ON COLUMN design.junction.geometry IS 'Authoritative local ENU PointZ, metres, SRID 0.';
COMMENT ON COLUMN design.path_segment.geometry IS 'Authoritative local ENU LineStringZ, metres, SRID 0; actual walkable surface.';
COMMENT ON COLUMN design.path_connector.geometry IS 'Authoritative local ENU PointZ, metres, SRID 0.';
COMMENT ON COLUMN design.poi.geometry IS 'Authoritative local ENU PointZ, metres, SRID 0. poi.elevation_m remains absolute elevation in the explicitly declared absolute vertical reference.';
COMMENT ON COLUMN design.terminus.geometry IS 'Authoritative local ENU PointZ, metres, SRID 0.';
COMMENT ON COLUMN design.zone.geometry IS 'Authoritative local ENU PolygonZ, metres, SRID 0. geographic_geometry was already nullable and remains nullable.';
COMMENT ON COLUMN design.zone_connector.geometry IS 'Authoritative local ENU PointZ, metres, SRID 0.';

CREATE FUNCTION design.guard_enu_component_geometry()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text; v_vertical_status text;
BEGIN
  IF NEW.event_map_version_id IS NULL THEN
    IF TG_OP='INSERT' THEN
      RAISE EXCEPTION 'New components require an Event Map Version' USING ERRCODE='check_violation';
    END IF;
    IF NEW.geometry IS DISTINCT FROM OLD.geometry THEN
      RAISE EXCEPTION 'Legacy/unversioned components cannot populate or change the new ENU geometry column; create a new NAVDER_ENU_3D_V1 Event Map Version' USING ERRCODE='check_violation';
    END IF;
    RETURN NEW;
  END IF;
  SELECT geometry_contract_version INTO v_contract FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract IS NULL THEN
    IF TG_OP='INSERT' THEN
      RAISE EXCEPTION 'Cannot add new components to a legacy geometry-contract version' USING ERRCODE='check_violation';
    END IF;
    IF NEW.geometry IS DISTINCT FROM OLD.geometry THEN
      RAISE EXCEPTION 'Legacy Event Map Versions cannot populate or change ENU geometry; create a new NAVDER_ENU_3D_V1 Event Map Version' USING ERRCODE='check_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF v_contract<>'NAVDER_ENU_3D_V1' OR NEW.geometry IS NULL OR ST_SRID(NEW.geometry)<>0 OR ST_NDims(NEW.geometry)<>3 OR ST_IsEmpty(NEW.geometry) OR NOT ST_IsValid(NEW.geometry) THEN
    RAISE EXCEPTION 'New components require non-empty XYZ local ENU geometry with SRID 0' USING ERRCODE='check_violation';
  END IF;
  IF TG_TABLE_NAME='path_segment' AND ST_3DLength(NEW.geometry)<=0 THEN
    RAISE EXCEPTION 'Path segment must have positive 3D length' USING ERRCODE='check_violation';
  END IF;
  IF TG_TABLE_NAME='zone' AND NOT ST_IsValid(NEW.geometry) THEN
    RAISE EXCEPTION 'ENU zone polygon must be valid' USING ERRCODE='check_violation';
  END IF;
  IF TG_TABLE_NAME='poi' THEN
    SELECT b.absolute_vertical_reference_status INTO v_vertical_status
      FROM design.event_map_version emv
      JOIN design.base_map_version b ON b.base_map_version_id=emv.base_map_version_id
     WHERE emv.event_map_id=NEW.event_map_id AND emv.event_map_version_id=NEW.event_map_version_id;
    IF v_vertical_status='KNOWN' AND NEW.elevation_m IS NULL THEN
      RAISE EXCEPTION 'New ENU POIs require absolute elevation_m when the Base Map Version absolute vertical reference is KNOWN' USING ERRCODE='check_violation';
    ELSIF v_vertical_status IN ('UNKNOWN','NOT_APPLICABLE') AND NEW.elevation_m IS NOT NULL THEN
      RAISE EXCEPTION 'poi.elevation_m must remain NULL when the Base Map Version absolute vertical reference is UNKNOWN or NOT_APPLICABLE' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
DO $triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['junction','path_segment','path_connector','poi','terminus','zone','zone_connector'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON design.%I FOR EACH ROW EXECUTE FUNCTION design.guard_enu_component_geometry()',t||'_enu_geometry_guard',t);
  END LOOP;
END;
$triggers$;

CREATE FUNCTION design.validate_event_map_enu_approval()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER AS $fn$
DECLARE v_status text; v_fp text; v_needs_validation boolean;
BEGIN
  IF TG_OP='INSERT' THEN
    v_needs_validation := NEW.status IN ('APPROVED','PUBLISHED');
  ELSE
    v_needs_validation := NEW.status IN ('APPROVED','PUBLISHED') AND OLD.status IS DISTINCT FROM NEW.status;
  END IF;
  IF v_needs_validation AND NEW.geometry_contract_version='NAVDER_ENU_3D_V1' THEN
    SELECT status,alignment_fingerprint_sha256 INTO v_status,v_fp
      FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
    IF v_status IS DISTINCT FROM 'APPROVED' OR v_fp IS NULL THEN
      RAISE EXCEPTION 'ENU Event Map Version requires an approved Base Map Version with alignment fingerprint' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.path_segment WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.junction WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.path_connector WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.poi WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.terminus WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.zone WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
      UNION ALL SELECT 1 FROM design.zone_connector WHERE event_map_version_id=NEW.event_map_version_id AND geometry IS NULL
    ) THEN RAISE EXCEPTION 'ENU Event Map Version contains a component without authoritative local geometry' USING ERRCODE='check_violation'; END IF;

    -- Junctions are graph nodes and must belong to one navigation level.
    IF EXISTS (
      SELECT 1 FROM design.junction j
       WHERE j.event_map_version_id=NEW.event_map_version_id
         AND j.navigation_level_id IS NULL
    ) THEN
      RAISE EXCEPTION 'Every junction in a NAVDER_ENU_3D_V1 Event Map Version must reference a navigation level in that same version' USING ERRCODE='check_violation';
    END IF;
    IF EXISTS (
      SELECT 1 FROM design.path_connector WHERE event_map_version_id=NEW.event_map_version_id AND navigation_level_id IS NULL
      UNION ALL SELECT 1 FROM design.zone_connector WHERE event_map_version_id=NEW.event_map_version_id AND navigation_level_id IS NULL
      UNION ALL SELECT 1 FROM design.terminus WHERE event_map_version_id=NEW.event_map_version_id AND navigation_level_id IS NULL
    ) THEN
      RAISE EXCEPTION 'Every path connector, zone connector and terminus in a NAVDER_ENU_3D_V1 Event Map Version must reference a navigation level in that same version; zones themselves may span levels' USING ERRCODE='check_violation';
    END IF;

    -- Ordinary path segments have one level. Segments which form a ramp,
    -- flight or escalator transition have no single level and must instead
    -- occur in exactly one of the transition association tables.
    IF EXISTS (
      SELECT 1 FROM design.path_segment ps
       WHERE ps.event_map_version_id=NEW.event_map_version_id
         AND (
           (ps.navigation_level_id IS NULL AND NOT (
             EXISTS (SELECT 1 FROM design.ramp_path_segment r WHERE r.event_map_version_id=ps.event_map_version_id AND r.path_segment_id=ps.path_segment_id) OR
             EXISTS (SELECT 1 FROM design.flight_path_segment f WHERE f.event_map_version_id=ps.event_map_version_id AND f.path_segment_id=ps.path_segment_id) OR
             EXISTS (SELECT 1 FROM design.escalator_path_segment e WHERE e.event_map_version_id=ps.event_map_version_id AND e.path_segment_id=ps.path_segment_id)
           )) OR
           (ps.navigation_level_id IS NOT NULL AND (
             EXISTS (SELECT 1 FROM design.ramp_path_segment r WHERE r.event_map_version_id=ps.event_map_version_id AND r.path_segment_id=ps.path_segment_id) OR
             EXISTS (SELECT 1 FROM design.flight_path_segment f WHERE f.event_map_version_id=ps.event_map_version_id AND f.path_segment_id=ps.path_segment_id) OR
             EXISTS (SELECT 1 FROM design.escalator_path_segment e WHERE e.event_map_version_id=ps.event_map_version_id AND e.path_segment_id=ps.path_segment_id)
           ))
         )
    ) THEN
      RAISE EXCEPTION 'Every ENU path segment must have one navigation level or be assigned exclusively to one vertical transition; it cannot be both' USING ERRCODE='check_violation';
    END IF;

    -- A level change between ordinary adjacent segments is only valid when
    -- an explicit transition segment lies between them.
    IF EXISTS (
      SELECT 1 FROM (
        SELECT ps.path_id,ps.sequence_no,ps.navigation_level_id,
               lag(ps.navigation_level_id) OVER (PARTITION BY ps.path_id ORDER BY ps.sequence_no) AS previous_level_id
          FROM design.path_segment ps
         WHERE ps.event_map_version_id=NEW.event_map_version_id
      ) ordered_segments
       WHERE ordered_segments.navigation_level_id IS NOT NULL
         AND ordered_segments.previous_level_id IS NOT NULL
         AND ordered_segments.navigation_level_id IS DISTINCT FROM ordered_segments.previous_level_id
    ) THEN
      RAISE EXCEPTION 'Adjacent ordinary path segments cannot change navigation level without an explicit vertical transition segment' USING ERRCODE='check_violation';
    END IF;

    -- When a path endpoint is a junction, its level must match the first or
    -- last ordinary segment. Transition-end topology is checked separately
    -- by the Studio API before approval.
    IF EXISTS (
      SELECT 1
        FROM design.path_endpoint pe
        JOIN design.junction j
          ON j.event_map_version_id=pe.event_map_version_id
         AND j.junction_id=pe.junction_id
        JOIN LATERAL (
          SELECT ps.navigation_level_id
            FROM design.path_segment ps
           WHERE ps.event_map_version_id=pe.event_map_version_id
             AND ps.path_id=pe.path_id
           ORDER BY CASE WHEN pe.endpoint_order=1 THEN ps.sequence_no END ASC,
                    CASE WHEN pe.endpoint_order=2 THEN ps.sequence_no END DESC
           LIMIT 1
        ) edge_segment ON true
       WHERE pe.event_map_version_id=NEW.event_map_version_id
         AND pe.junction_id IS NOT NULL
         AND edge_segment.navigation_level_id IS NOT NULL
         AND edge_segment.navigation_level_id IS DISTINCT FROM j.navigation_level_id
    ) THEN
      RAISE EXCEPTION 'A path endpoint junction and its adjoining ordinary path segment must belong to the same navigation level' USING ERRCODE='check_violation';
    END IF;

    -- Do not rely solely on row-level guards: verify transition level pairs
    -- and direction permissions again at the Event Map Version boundary.
    IF EXISTS (
      SELECT 1 FROM design.ramp r WHERE r.event_map_version_id=NEW.event_map_version_id
       AND (r.from_navigation_level_id IS NULL OR r.to_navigation_level_id IS NULL OR r.allow_from_to IS NULL OR r.allow_to_from IS NULL)
      UNION ALL
      SELECT 1 FROM design.flight f WHERE f.event_map_version_id=NEW.event_map_version_id
       AND (f.from_navigation_level_id IS NULL OR f.to_navigation_level_id IS NULL OR f.allow_from_to IS NULL OR f.allow_to_from IS NULL)
      UNION ALL
      SELECT 1 FROM design.escalator e WHERE e.event_map_version_id=NEW.event_map_version_id
       AND (e.from_navigation_level_id IS NULL OR e.to_navigation_level_id IS NULL OR e.allow_from_to IS NULL OR e.allow_to_from IS NULL)
    ) THEN
      RAISE EXCEPTION 'Every ENU ramp, flight and escalator must connect two navigation levels and declare permitted directions' USING ERRCODE='check_violation';
    END IF;

    -- Transition linework belongs to the path containing that transition's
    -- own from/to landing connectors. traversal_path remains the route grouping;
    -- its outer start connector and destination POI do not define transition landings.
    IF EXISTS (
      SELECT 1 FROM design.ramp_path_segment x
      JOIN design.ramp r ON r.event_map_version_id=x.event_map_version_id AND r.ramp_id=x.ramp_id
      JOIN design.traversal_path tp ON tp.event_map_version_id=r.event_map_version_id AND tp.traversal_path_id=r.traversal_path_id
      JOIN design.path_connector route_start ON route_start.event_map_version_id=tp.event_map_version_id AND route_start.path_connector_id=tp.path_connector_id
      JOIN design.path_connector fc ON fc.event_map_version_id=r.event_map_version_id AND fc.path_connector_id=r.from_path_connector_id
      JOIN design.path_connector tc ON tc.event_map_version_id=r.event_map_version_id AND tc.path_connector_id=r.to_path_connector_id
      JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
      WHERE x.event_map_version_id=NEW.event_map_version_id AND (ps.path_id IS DISTINCT FROM route_start.path_id OR fc.path_id IS DISTINCT FROM route_start.path_id OR tc.path_id IS DISTINCT FROM route_start.path_id)
      UNION ALL
      SELECT 1 FROM design.flight_path_segment x
      JOIN design.flight f ON f.event_map_version_id=x.event_map_version_id AND f.flight_id=x.flight_id
      JOIN design.staircase st ON st.event_map_version_id=f.event_map_version_id AND st.staircase_id=f.staircase_id
      JOIN design.traversal_path tp ON tp.event_map_version_id=st.event_map_version_id AND tp.traversal_path_id=st.traversal_path_id
      JOIN design.path_connector route_start ON route_start.event_map_version_id=tp.event_map_version_id AND route_start.path_connector_id=tp.path_connector_id
      JOIN design.path_connector fc ON fc.event_map_version_id=f.event_map_version_id AND fc.path_connector_id=f.from_path_connector_id
      JOIN design.path_connector tc ON tc.event_map_version_id=f.event_map_version_id AND tc.path_connector_id=f.to_path_connector_id
      JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
      WHERE x.event_map_version_id=NEW.event_map_version_id AND (ps.path_id IS DISTINCT FROM route_start.path_id OR fc.path_id IS DISTINCT FROM route_start.path_id OR tc.path_id IS DISTINCT FROM route_start.path_id)
      UNION ALL
      SELECT 1 FROM design.escalator_path_segment x
      JOIN design.escalator e ON e.event_map_version_id=x.event_map_version_id AND e.escalator_id=x.escalator_id
      JOIN design.traversal_path tp ON tp.event_map_version_id=e.event_map_version_id AND tp.traversal_path_id=e.traversal_path_id
      JOIN design.path_connector route_start ON route_start.event_map_version_id=tp.event_map_version_id AND route_start.path_connector_id=tp.path_connector_id
      JOIN design.path_connector fc ON fc.event_map_version_id=e.event_map_version_id AND fc.path_connector_id=e.from_path_connector_id
      JOIN design.path_connector tc ON tc.event_map_version_id=e.event_map_version_id AND tc.path_connector_id=e.to_path_connector_id
      JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
      WHERE x.event_map_version_id=NEW.event_map_version_id AND (ps.path_id IS DISTINCT FROM route_start.path_id OR fc.path_id IS DISTINCT FROM route_start.path_id OR tc.path_id IS DISTINCT FROM route_start.path_id)
    ) THEN
      RAISE EXCEPTION 'Every transition path segment must belong to the design.path containing that transition''s own from/to landing connectors' USING ERRCODE='check_violation';
    END IF;

    -- Each transition must have explicit linework; staircase flights are the
    -- level-to-level units within a staircase. Elevators require at least two
    -- stops and one directed connection between stops.
    IF EXISTS (
      SELECT 1 FROM design.ramp r WHERE r.event_map_version_id=NEW.event_map_version_id
       AND NOT EXISTS (SELECT 1 FROM design.ramp_path_segment x WHERE x.event_map_version_id=r.event_map_version_id AND x.ramp_id=r.ramp_id)
      UNION ALL
      SELECT 1 FROM design.flight f WHERE f.event_map_version_id=NEW.event_map_version_id
       AND NOT EXISTS (SELECT 1 FROM design.flight_path_segment x WHERE x.event_map_version_id=f.event_map_version_id AND x.flight_id=f.flight_id)
      UNION ALL
      SELECT 1 FROM design.escalator e WHERE e.event_map_version_id=NEW.event_map_version_id
       AND NOT EXISTS (SELECT 1 FROM design.escalator_path_segment x WHERE x.event_map_version_id=e.event_map_version_id AND x.escalator_id=e.escalator_id)
      UNION ALL
      SELECT 1 FROM design.staircase st WHERE st.event_map_version_id=NEW.event_map_version_id
       AND NOT EXISTS (SELECT 1 FROM design.flight f WHERE f.event_map_version_id=st.event_map_version_id AND f.staircase_id=st.staircase_id)
      UNION ALL
      SELECT 1 FROM design.elevator e WHERE e.event_map_version_id=NEW.event_map_version_id
       AND ((SELECT count(*) FROM design.elevator_stop es WHERE es.event_map_version_id=e.event_map_version_id AND es.elevator_id=e.elevator_id)<2
         OR NOT EXISTS (SELECT 1 FROM design.elevator_stop_connection ec WHERE ec.event_map_version_id=e.event_map_version_id AND ec.elevator_id=e.elevator_id))
    ) THEN
      RAISE EXCEPTION 'Every ENU vertical transition requires its associated path segments or, for an elevator, at least two stops and a directed stop connection' USING ERRCODE='check_violation';
    END IF;

    -- The transition association's sequence_no must preserve the order of
    -- the corresponding path_segment sequence within the same transition.
    IF EXISTS (
      SELECT 1 FROM (
        SELECT x.event_map_version_id,x.ramp_id AS transition_id,x.sequence_no AS transition_order,ps.sequence_no AS path_order,
               row_number() OVER(PARTITION BY x.event_map_version_id,x.ramp_id ORDER BY x.sequence_no) AS transition_rank,
               row_number() OVER(PARTITION BY x.event_map_version_id,x.ramp_id ORDER BY ps.sequence_no) AS path_rank
          FROM design.ramp_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT x.event_map_version_id,x.flight_id,x.sequence_no,ps.sequence_no,
               row_number() OVER(PARTITION BY x.event_map_version_id,x.flight_id ORDER BY x.sequence_no),
               row_number() OVER(PARTITION BY x.event_map_version_id,x.flight_id ORDER BY ps.sequence_no)
          FROM design.flight_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT x.event_map_version_id,x.escalator_id,x.sequence_no,ps.sequence_no,
               row_number() OVER(PARTITION BY x.event_map_version_id,x.escalator_id ORDER BY x.sequence_no),
               row_number() OVER(PARTITION BY x.event_map_version_id,x.escalator_id ORDER BY ps.sequence_no)
          FROM design.escalator_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
      ) ordered_transition_segments
       WHERE transition_rank<>path_rank
    ) THEN
      RAISE EXCEPTION 'Transition path-segment association order must match the underlying path-segment order' USING ERRCODE='check_violation';
    END IF;

    -- A transition occupies one uninterrupted range in the parent design.path.
    -- This catches an ordinary or another transition segment interleaved between
    -- two segments assigned to the same ramp, flight or escalator.
    IF EXISTS (
      WITH transition_path_sequences AS (
        SELECT 'RAMP'::text AS transition_kind,x.event_map_version_id,x.ramp_id AS transition_id,ps.path_id,ps.sequence_no
          FROM design.ramp_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'FLIGHT',x.event_map_version_id,x.flight_id,ps.path_id,ps.sequence_no
          FROM design.flight_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'ESCALATOR',x.event_map_version_id,x.escalator_id,ps.path_id,ps.sequence_no
          FROM design.escalator_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
      )
      SELECT 1 FROM transition_path_sequences
       GROUP BY transition_kind,event_map_version_id,transition_id,path_id
      HAVING max(sequence_no)-min(sequence_no)+1<>count(*)
    ) THEN
      RAISE EXCEPTION 'Each ramp, flight and escalator must occupy one contiguous range of design.path.sequence_no values; no ordinary or other transition segment may be interleaved' USING ERRCODE='check_violation';
    END IF;

    -- Consecutive flights within one staircase must share the same landing
    -- connector and level. Flight sequence is derived from the ordered path
    -- segment sequence because the legacy flight table has no sequence field.
    IF EXISTS (
      WITH flight_ranges AS (
        SELECT f.staircase_id,f.flight_id,f.from_navigation_level_id,f.to_navigation_level_id,
               f.from_path_connector_id,f.to_path_connector_id,f.endpoint_tolerance_m,
               min(ps.sequence_no) AS first_path_sequence
          FROM design.flight f
          JOIN design.flight_path_segment x ON x.event_map_version_id=f.event_map_version_id AND x.flight_id=f.flight_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE f.event_map_version_id=NEW.event_map_version_id
         GROUP BY f.staircase_id,f.flight_id,f.from_navigation_level_id,f.to_navigation_level_id,
                  f.from_path_connector_id,f.to_path_connector_id,f.endpoint_tolerance_m
      ), ordered_flights AS (
        SELECT fr.*,lag(to_navigation_level_id) OVER(PARTITION BY staircase_id ORDER BY first_path_sequence) AS previous_to_level,
               lag(to_path_connector_id) OVER(PARTITION BY staircase_id ORDER BY first_path_sequence) AS previous_to_connector
          FROM flight_ranges fr
      )
      SELECT 1 FROM ordered_flights
       WHERE previous_to_level IS NOT NULL
         AND (previous_to_level IS DISTINCT FROM from_navigation_level_id
           OR previous_to_connector IS DISTINCT FROM from_path_connector_id)
    ) THEN
      RAISE EXCEPTION 'Consecutive flights in a staircase must share the same landing connector and navigation level' USING ERRCODE='check_violation';
    END IF;

    -- Where ordinary segments adjoin a transition, their levels must agree
    -- with the transition's declared from/to levels. If the transition is at
    -- a path boundary, a junction endpoint (when present) supplies that check.
    IF EXISTS (
      WITH transition_parts AS (
        SELECT 'RAMP'::text AS transition_type,r.ramp_id AS transition_id,
               r.from_navigation_level_id,r.to_navigation_level_id,
               x.event_map_version_id,ps.path_id,ps.sequence_no
          FROM design.ramp_path_segment x
          JOIN design.ramp r ON r.event_map_version_id=x.event_map_version_id AND r.ramp_id=x.ramp_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'FLIGHT',f.flight_id,f.from_navigation_level_id,f.to_navigation_level_id,
               x.event_map_version_id,ps.path_id,ps.sequence_no
          FROM design.flight_path_segment x
          JOIN design.flight f ON f.event_map_version_id=x.event_map_version_id AND f.flight_id=x.flight_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'ESCALATOR',e.escalator_id,e.from_navigation_level_id,e.to_navigation_level_id,
               x.event_map_version_id,ps.path_id,ps.sequence_no
          FROM design.escalator_path_segment x
          JOIN design.escalator e ON e.event_map_version_id=x.event_map_version_id AND e.escalator_id=x.escalator_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE x.event_map_version_id=NEW.event_map_version_id
      ), transition_groups AS (
        SELECT transition_type,transition_id,event_map_version_id,path_id,
               from_navigation_level_id,to_navigation_level_id,
               min(sequence_no) AS first_sequence_no,max(sequence_no) AS last_sequence_no
          FROM transition_parts
         GROUP BY transition_type,transition_id,event_map_version_id,path_id,from_navigation_level_id,to_navigation_level_id
      )
      SELECT 1 FROM transition_groups tg
      LEFT JOIN LATERAL (
        SELECT ps.path_segment_id,ps.navigation_level_id FROM design.path_segment ps
         WHERE ps.event_map_version_id=tg.event_map_version_id AND ps.path_id=tg.path_id AND ps.sequence_no<tg.first_sequence_no
         ORDER BY ps.sequence_no DESC LIMIT 1
      ) previous_segment ON true
      LEFT JOIN LATERAL (
        SELECT ps.path_segment_id,ps.navigation_level_id FROM design.path_segment ps
         WHERE ps.event_map_version_id=tg.event_map_version_id AND ps.path_id=tg.path_id AND ps.sequence_no>tg.last_sequence_no
         ORDER BY ps.sequence_no ASC LIMIT 1
      ) next_segment ON true
      LEFT JOIN design.path_endpoint start_endpoint
        ON start_endpoint.event_map_version_id=tg.event_map_version_id AND start_endpoint.path_id=tg.path_id AND start_endpoint.endpoint_order=1
      LEFT JOIN design.junction start_junction
        ON start_junction.event_map_version_id=start_endpoint.event_map_version_id AND start_junction.junction_id=start_endpoint.junction_id
      LEFT JOIN design.path_endpoint end_endpoint
        ON end_endpoint.event_map_version_id=tg.event_map_version_id AND end_endpoint.path_id=tg.path_id AND end_endpoint.endpoint_order=2
      LEFT JOIN design.junction end_junction
        ON end_junction.event_map_version_id=end_endpoint.event_map_version_id AND end_junction.junction_id=end_endpoint.junction_id
      WHERE (previous_segment.navigation_level_id IS NOT NULL AND previous_segment.navigation_level_id IS DISTINCT FROM tg.from_navigation_level_id)
         OR (next_segment.navigation_level_id IS NOT NULL AND next_segment.navigation_level_id IS DISTINCT FROM tg.to_navigation_level_id)
         OR (previous_segment.path_segment_id IS NULL AND start_junction.navigation_level_id IS NOT NULL AND start_junction.navigation_level_id IS DISTINCT FROM tg.from_navigation_level_id)
         OR (next_segment.path_segment_id IS NULL AND end_junction.navigation_level_id IS NOT NULL AND end_junction.navigation_level_id IS DISTINCT FROM tg.to_navigation_level_id)
    ) THEN
      RAISE EXCEPTION 'Vertical transition from/to levels must match adjoining ordinary path segments or junction endpoints' USING ERRCODE='check_violation';
    END IF;

    -- Revalidate current POI access associations. A POI may have connectors
    -- on multiple levels; each access edge must still resolve to valid ENU
    -- geometry and a level-classified connector in this same version.
    IF EXISTS (
      SELECT 1 FROM design.poi_path_connector ppc
      JOIN design.poi p ON p.event_map_version_id=ppc.event_map_version_id AND p.poi_id=ppc.poi_id
      JOIN design.path_connector pc ON pc.event_map_version_id=ppc.event_map_version_id AND pc.path_connector_id=ppc.path_connector_id
      WHERE ppc.event_map_version_id=NEW.event_map_version_id
        AND (p.geometry IS NULL OR pc.geometry IS NULL OR pc.navigation_level_id IS NULL)
    ) THEN
      RAISE EXCEPTION 'Every POI access association must resolve to POI geometry and a level-classified path connector in the same Event Map Version' USING ERRCODE='check_violation';
    END IF;

    -- Revalidate every crossing at the version boundary against the CURRENT
    -- referenced geometries; row-level insert/update checks alone are insufficient.
    IF EXISTS (
      SELECT 1
        FROM design.crossing c
        JOIN design.path_segment ps ON ps.event_map_version_id=c.event_map_version_id AND ps.path_segment_id=c.path_segment_id
        JOIN design.junction ja ON ja.event_map_version_id=c.event_map_version_id AND ja.junction_id=c.junction_a_id
        JOIN design.junction jb ON jb.event_map_version_id=c.event_map_version_id AND jb.junction_id=c.junction_b_id
       WHERE c.event_map_version_id=NEW.event_map_version_id
         AND (ps.navigation_level_id IS NULL OR ps.navigation_level_id IS DISTINCT FROM ja.navigation_level_id
           OR ps.navigation_level_id IS DISTINCT FROM jb.navigation_level_id
           OR ps.geometry IS NULL OR ja.geometry IS NULL OR jb.geometry IS NULL
           OR ST_3DDistance(ST_StartPoint(ps.geometry),ja.geometry)>c.endpoint_tolerance_m
           OR ST_3DDistance(ST_EndPoint(ps.geometry),jb.geometry)>c.endpoint_tolerance_m)
    ) THEN
      RAISE EXCEPTION 'Event Map Version approval failed: one or more crossings no longer match current path-segment and A/B junction geometry or level membership' USING ERRCODE='check_violation';
    END IF;

    -- Revalidate transition linework against each transition's independent
    -- landing connectors, then validate direct transition-to-transition hand-offs.
    IF EXISTS (
      WITH transition_parts AS (
        SELECT 'RAMP'::text AS kind,r.ramp_id AS transition_id,r.event_map_version_id,
               r.from_navigation_level_id,r.to_navigation_level_id,r.from_path_connector_id,r.to_path_connector_id,
               r.endpoint_tolerance_m,fc.path_id AS expected_path_id,ps.path_id AS segment_path_id,
               ps.sequence_no AS route_sequence,x.sequence_no,ps.geometry
          FROM design.ramp r
          JOIN design.traversal_path tp ON tp.event_map_version_id=r.event_map_version_id AND tp.traversal_path_id=r.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.ramp_path_segment x ON x.event_map_version_id=r.event_map_version_id AND x.ramp_id=r.ramp_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE r.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'FLIGHT',f.flight_id,f.event_map_version_id,
               f.from_navigation_level_id,f.to_navigation_level_id,f.from_path_connector_id,f.to_path_connector_id,
               f.endpoint_tolerance_m,fc.path_id,ps.path_id,ps.sequence_no,x.sequence_no,ps.geometry
          FROM design.flight f
          JOIN design.staircase st ON st.event_map_version_id=f.event_map_version_id AND st.staircase_id=f.staircase_id
          JOIN design.traversal_path tp ON tp.event_map_version_id=st.event_map_version_id AND tp.traversal_path_id=st.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.flight_path_segment x ON x.event_map_version_id=f.event_map_version_id AND x.flight_id=f.flight_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE f.event_map_version_id=NEW.event_map_version_id
        UNION ALL
        SELECT 'ESCALATOR',e.escalator_id,e.event_map_version_id,
               e.from_navigation_level_id,e.to_navigation_level_id,e.from_path_connector_id,e.to_path_connector_id,
               e.endpoint_tolerance_m,fc.path_id,ps.path_id,ps.sequence_no,x.sequence_no,ps.geometry
          FROM design.escalator e
          JOIN design.traversal_path tp ON tp.event_map_version_id=e.event_map_version_id AND tp.traversal_path_id=e.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.escalator_path_segment x ON x.event_map_version_id=e.event_map_version_id AND x.escalator_id=e.escalator_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE e.event_map_version_id=NEW.event_map_version_id
      ), ordered AS (
        SELECT tp.*,row_number() OVER(PARTITION BY kind,transition_id ORDER BY sequence_no) AS rn,
               lag(ST_EndPoint(geometry)) OVER(PARTITION BY kind,transition_id ORDER BY sequence_no) AS previous_end,
               first_value(ST_StartPoint(geometry)) OVER(PARTITION BY kind,transition_id ORDER BY sequence_no) AS first_start,
               last_value(ST_EndPoint(geometry)) OVER(PARTITION BY kind,transition_id ORDER BY sequence_no ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS last_end,
               count(*) OVER(PARTITION BY kind,transition_id) AS segment_count
          FROM transition_parts tp
      )
      SELECT 1 FROM ordered o
      JOIN design.path_connector fc ON fc.event_map_version_id=o.event_map_version_id AND fc.path_connector_id=o.from_path_connector_id
      JOIN design.path_connector tc ON tc.event_map_version_id=o.event_map_version_id AND tc.path_connector_id=o.to_path_connector_id
      WHERE o.from_navigation_level_id IS NULL OR o.to_navigation_level_id IS NULL OR o.endpoint_tolerance_m IS NULL
         OR fc.navigation_level_id IS DISTINCT FROM o.from_navigation_level_id OR tc.navigation_level_id IS DISTINCT FROM o.to_navigation_level_id
         OR fc.path_id IS DISTINCT FROM tc.path_id OR fc.path_id IS DISTINCT FROM o.expected_path_id
         OR o.segment_path_id IS DISTINCT FROM o.expected_path_id
         OR o.sequence_no<>o.rn OR o.segment_count<1
         OR o.geometry IS NULL OR ST_SRID(o.geometry)<>0 OR ST_NDims(o.geometry)<>3 OR ST_IsEmpty(o.geometry) OR GeometryType(o.geometry)<>'LINESTRING'
         OR (o.previous_end IS NOT NULL AND ST_3DDistance(o.previous_end,ST_StartPoint(o.geometry))>o.endpoint_tolerance_m)
         OR ST_3DDistance(o.first_start,fc.geometry)>o.endpoint_tolerance_m
         OR ST_3DDistance(o.last_end,tc.geometry)>o.endpoint_tolerance_m
    ) THEN RAISE EXCEPTION 'Event Map Version approval failed: transition linework must be ordered, 3D-continuous and terminate at its own level-matched landing connectors' USING ERRCODE='check_violation'; END IF;

    -- A direct hand-off exists when the final transition segment and the first
    -- segment of the next transition are consecutive on the same authored path.
    -- Such a hand-off must reuse the exact landing connector identity and level.
    IF EXISTS (
      WITH transition_ranges AS (
        SELECT 'RAMP'::text AS kind,r.ramp_id AS transition_id,r.event_map_version_id,
               r.from_navigation_level_id,r.to_navigation_level_id,r.from_path_connector_id,r.to_path_connector_id,
               fc.path_id,MIN(ps.sequence_no) AS first_sequence,MAX(ps.sequence_no) AS last_sequence
          FROM design.ramp r JOIN design.traversal_path tp ON tp.event_map_version_id=r.event_map_version_id AND tp.traversal_path_id=r.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.ramp_path_segment x ON x.event_map_version_id=r.event_map_version_id AND x.ramp_id=r.ramp_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE r.event_map_version_id=NEW.event_map_version_id
         GROUP BY r.ramp_id,r.event_map_version_id,r.from_navigation_level_id,r.to_navigation_level_id,r.from_path_connector_id,r.to_path_connector_id,fc.path_id
        UNION ALL
        SELECT 'FLIGHT',f.flight_id,f.event_map_version_id,f.from_navigation_level_id,f.to_navigation_level_id,f.from_path_connector_id,f.to_path_connector_id,
               fc.path_id,MIN(ps.sequence_no),MAX(ps.sequence_no)
          FROM design.flight f JOIN design.staircase st ON st.event_map_version_id=f.event_map_version_id AND st.staircase_id=f.staircase_id
          JOIN design.traversal_path tp ON tp.event_map_version_id=st.event_map_version_id AND tp.traversal_path_id=st.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.flight_path_segment x ON x.event_map_version_id=f.event_map_version_id AND x.flight_id=f.flight_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE f.event_map_version_id=NEW.event_map_version_id
         GROUP BY f.flight_id,f.event_map_version_id,f.from_navigation_level_id,f.to_navigation_level_id,f.from_path_connector_id,f.to_path_connector_id,fc.path_id
        UNION ALL
        SELECT 'ESCALATOR',e.escalator_id,e.event_map_version_id,e.from_navigation_level_id,e.to_navigation_level_id,e.from_path_connector_id,e.to_path_connector_id,
               fc.path_id,MIN(ps.sequence_no),MAX(ps.sequence_no)
          FROM design.escalator e JOIN design.traversal_path tp ON tp.event_map_version_id=e.event_map_version_id AND tp.traversal_path_id=e.traversal_path_id
          JOIN design.path_connector fc ON fc.event_map_version_id=tp.event_map_version_id AND fc.path_connector_id=tp.path_connector_id
          JOIN design.escalator_path_segment x ON x.event_map_version_id=e.event_map_version_id AND x.escalator_id=e.escalator_id
          JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id
         WHERE e.event_map_version_id=NEW.event_map_version_id
         GROUP BY e.escalator_id,e.event_map_version_id,e.from_navigation_level_id,e.to_navigation_level_id,e.from_path_connector_id,e.to_path_connector_id,fc.path_id
      ), ordered_ranges AS (
        SELECT tr.*,LEAD(first_sequence) OVER(PARTITION BY path_id ORDER BY first_sequence) AS next_first_sequence,
               LEAD(from_navigation_level_id) OVER(PARTITION BY path_id ORDER BY first_sequence) AS next_from_level,
               LEAD(from_path_connector_id) OVER(PARTITION BY path_id ORDER BY first_sequence) AS next_from_connector
          FROM transition_ranges tr
      )
      SELECT 1 FROM ordered_ranges
       WHERE last_sequence+1=next_first_sequence
         AND (to_navigation_level_id IS DISTINCT FROM next_from_level
           OR to_path_connector_id IS DISTINCT FROM next_from_connector)
    ) THEN
      RAISE EXCEPTION 'Event Map Version approval failed: directly consecutive transitions must share the exact connecting landing connector and navigation level' USING ERRCODE='check_violation';
    END IF;

    IF NEW.status='PUBLISHED' AND EXISTS (
      SELECT 1 FROM design.base_map_version_transform_pipeline p
      WHERE p.base_map_version_id=NEW.base_map_version_id
        AND p.pipeline_type IN ('ENU_TO_WGS84_3D','WGS84_3D_TO_ENU')
        AND p.pipeline_status<>'READY'
    ) THEN
      RAISE EXCEPTION 'An Event Map Version cannot be published for Attendee use while either WGS84 3D transformation is unavailable' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
COMMENT ON FUNCTION design.validate_event_map_enu_approval() IS 'SECURITY INVOKER by design: the trusted API login must inherit SELECT access from navder_studio_design_rw and UPDATE(status) from navder_studio_approval_executor. Database approval checks require an approved Base Map Version, complete ENU geometry, current crossing validation and current transition geometry/handoffs. Before the Studio approval capability updates status, the Studio API Approve endpoint MUST run server-side ordinary path-to-transition graph validation: exact connector identity, navigation level, directed route sequence and 3D endpoint tolerance. Blender UI validation alone is insufficient; a failed API validation must leave the version DRAFT. Publication additionally requires both attendee-facing WGS84 3D pipelines READY.';
CREATE TRIGGER zzz_event_map_enu_approval_guard
BEFORE INSERT OR UPDATE OF status ON design.event_map_version
FOR EACH ROW EXECUTE FUNCTION design.validate_event_map_enu_approval();

-- PostgreSQL fires same-timing/event triggers alphabetically by trigger name.
-- The Migration 023 lifecycle triggers (event_map_version_lifecycle_guard,
-- event_map_version_replacement_approval_guard and
-- event_map_version_requires_approved_base) therefore run before
-- zzz_event_map_enu_approval_guard. The later zzzz runtime-publication guard
-- runs after it. This is derived from the supplied post-023 schema catalogue;
-- no live catalogue query is performed by this review-only draft.
-- Runtime publication pin enforcement is installed after geometry_contract_version
-- exists; legacy Event Map Versions remain outside this new publication contract.
CREATE FUNCTION design.validate_event_map_version_runtime_publication()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_bmv bigint; v_emv_status text; v_geometry_contract text; v_bmv_status text; v_max_sequence integer;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('navder:runtime-publication:'||NEW.event_map_version_id::text||':'||NEW.runtime_target,0));
  SELECT base_map_version_id,status,geometry_contract_version INTO v_bmv,v_emv_status,v_geometry_contract
    FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF NOT FOUND OR v_bmv IS DISTINCT FROM NEW.base_map_version_id THEN
    RAISE EXCEPTION 'Runtime publication must reference the exact Event Map Version and its own Base Map Version' USING ERRCODE='check_violation';
  END IF;
  IF v_emv_status NOT IN ('APPROVED','PUBLISHED') THEN
    RAISE EXCEPTION 'Runtime publication requires an APPROVED or already PUBLISHED Event Map Version' USING ERRCODE='check_violation';
  END IF;
  IF v_geometry_contract IS DISTINCT FROM 'NAVDER_ENU_3D_V1' THEN
    RAISE EXCEPTION 'Runtime environment publication is only supported for NAVDER_ENU_3D_V1 Event Map Versions; legacy versions remain unchanged' USING ERRCODE='check_violation';
  END IF;
  SELECT status INTO v_bmv_status FROM design.base_map_version WHERE base_map_version_id=NEW.base_map_version_id;
  IF v_bmv_status IS DISTINCT FROM 'APPROVED' THEN
    RAISE EXCEPTION 'Runtime publication requires an APPROVED Base Map Version' USING ERRCODE='check_violation';
  END IF;
  SELECT max(publication_sequence) INTO v_max_sequence
    FROM design.event_map_version_runtime_publication
   WHERE event_map_version_id=NEW.event_map_version_id AND runtime_target=NEW.runtime_target;
  IF NEW.publication_sequence IS DISTINCT FROM COALESCE(v_max_sequence,0)+1 THEN
    RAISE EXCEPTION 'Runtime publication sequence must be the next sequence for this Event Map Version and target' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER event_map_version_runtime_publication_guard
BEFORE INSERT ON design.event_map_version_runtime_publication
FOR EACH ROW EXECUTE FUNCTION design.validate_event_map_version_runtime_publication();

CREATE FUNCTION design.validate_runtime_publication_asset()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_target text;
BEGIN
  SELECT runtime_target INTO v_target
    FROM design.event_map_version_runtime_publication
   WHERE runtime_publication_id=NEW.runtime_publication_id
     AND base_map_version_id=NEW.base_map_version_id
     AND environment_representation_revision_id=NEW.environment_representation_revision_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Runtime publication asset must belong to an existing publication with the same representation revision' USING ERRCODE='foreign_key_violation';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM design.base_map_version_spatial_asset_runtime_approval a
     WHERE a.base_map_version_id=NEW.base_map_version_id
       AND a.environment_representation_revision_id=NEW.environment_representation_revision_id
       AND a.runtime_approval_id=NEW.runtime_approval_id
       AND a.runtime_target=v_target
  ) THEN
    RAISE EXCEPTION 'Every runtime publication asset must have an approval for the same runtime target and representation revision' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER runtime_publication_asset_guard
BEFORE INSERT ON design.event_map_version_runtime_publication_asset
FOR EACH ROW EXECUTE FUNCTION design.validate_runtime_publication_asset();

CREATE FUNCTION design.ensure_runtime_publication_has_assets()
RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM design.event_map_version_runtime_publication_asset a
     WHERE a.runtime_publication_id=NEW.runtime_publication_id
  ) THEN
    RAISE EXCEPTION 'A runtime publication must contain at least one approved runtime asset' USING ERRCODE='check_violation';
  END IF;
  RETURN NULL;
END;
$fn$;
CREATE CONSTRAINT TRIGGER runtime_publication_nonempty_guard
AFTER INSERT ON design.event_map_version_runtime_publication
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION design.ensure_runtime_publication_has_assets();

CREATE FUNCTION design.guard_event_map_version_runtime_publication()
RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
  IF NEW.status='PUBLISHED' AND NEW.geometry_contract_version='NAVDER_ENU_3D_V1' THEN
    IF TG_OP='INSERT' THEN
      RAISE EXCEPTION 'Create and approve the Event Map Version, record its runtime publication pin, then transition it to PUBLISHED' USING ERRCODE='check_violation';
    END IF;
    IF NOT EXISTS (
      SELECT 1
        FROM design.event_map_version_runtime_publication p
        JOIN design.event_map_version_runtime_publication_asset a
          ON a.runtime_publication_id=p.runtime_publication_id
       WHERE p.event_map_id=NEW.event_map_id
         AND p.event_map_version_id=NEW.event_map_version_id
    ) THEN
      RAISE EXCEPTION 'An Event Map Version cannot become PUBLISHED without a runtime publication pinning its environment representation revision and approved runtime assets' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER zzzz_event_map_version_runtime_publication_guard
BEFORE INSERT OR UPDATE ON design.event_map_version
FOR EACH ROW EXECUTE FUNCTION design.guard_event_map_version_runtime_publication();

-- ---------------- F. VERSIONED NAVIGATION LEVELS / TRANSITIONS ---------------
CREATE TABLE design.navigation_level (
    navigation_level_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    event_id bigint NOT NULL,
    event_map_id bigint NOT NULL,
    event_map_version_id bigint NOT NULL,
    map_component_identity_id bigint NOT NULL,
    level_code text NOT NULL,
    name text NOT NULL,
    level_order integer NOT NULL,
    reference_z_m numeric(20,9),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT navigation_level_nonblank_ck CHECK(btrim(level_code)<>'' AND btrim(name)<>''),
    CONSTRAINT navigation_level_order_ck CHECK(level_order>0 AND (reference_z_m IS NULL OR reference_z_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric))),
    CONSTRAINT navigation_level_code_uq UNIQUE(event_map_version_id,level_code),
    CONSTRAINT navigation_level_order_uq UNIQUE(event_map_version_id,level_order),
    CONSTRAINT navigation_level_version_id_uq UNIQUE(event_map_version_id,navigation_level_id),
    CONSTRAINT navigation_level_event_map_fk FOREIGN KEY(event_id,event_map_id) REFERENCES design.event_map(event_id,event_map_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT navigation_level_version_fk FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT navigation_level_identity_fk FOREIGN KEY(event_map_id,map_component_identity_id) REFERENCES design.map_component_identity(event_map_id,map_component_identity_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
COMMENT ON COLUMN design.navigation_level.reference_z_m IS 'Optional representative local ENU Up value in metres for display/reference only. A navigation level is a semantic navigable surface/stratum, not a constant-Z plane; individual junction and path geometry retains its actual XYZ coordinates and may vary in Z.';

-- Explicit level membership for graph nodes and ordinary path segments.
-- Existing rows remain NULL: no legacy records are backfilled or reclassified.
ALTER TABLE design.junction ADD COLUMN navigation_level_id bigint;
ALTER TABLE design.path_segment ADD COLUMN navigation_level_id bigint;
ALTER TABLE design.path_connector ADD COLUMN navigation_level_id bigint;
ALTER TABLE design.zone_connector ADD COLUMN navigation_level_id bigint;
ALTER TABLE design.terminus ADD COLUMN navigation_level_id bigint;
ALTER TABLE design.junction ADD CONSTRAINT junction_navigation_level_fk
  FOREIGN KEY(event_map_version_id,navigation_level_id)
  REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.path_segment ADD CONSTRAINT path_segment_navigation_level_fk
  FOREIGN KEY(event_map_version_id,navigation_level_id)
  REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.path_connector ADD CONSTRAINT path_connector_navigation_level_fk
  FOREIGN KEY(event_map_version_id,navigation_level_id)
  REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.zone_connector ADD CONSTRAINT zone_connector_navigation_level_fk
  FOREIGN KEY(event_map_version_id,navigation_level_id)
  REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.terminus ADD CONSTRAINT terminus_navigation_level_fk
  FOREIGN KEY(event_map_version_id,navigation_level_id)
  REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
-- This candidate key lets elevator_stop prove that its connector is on the
-- exact same level and Event Map Version as the stop.
ALTER TABLE design.path_connector ADD CONSTRAINT path_connector_version_level_id_uq
  UNIQUE(event_map_version_id,navigation_level_id,path_connector_id);
CREATE INDEX junction_navigation_level_idx ON design.junction(event_map_version_id,navigation_level_id);
CREATE INDEX path_segment_navigation_level_idx ON design.path_segment(event_map_version_id,navigation_level_id);
CREATE INDEX path_connector_navigation_level_idx ON design.path_connector(event_map_version_id,navigation_level_id);
CREATE INDEX zone_connector_navigation_level_idx ON design.zone_connector(event_map_version_id,navigation_level_id);
CREATE INDEX terminus_navigation_level_idx ON design.terminus(event_map_version_id,navigation_level_id);
COMMENT ON COLUMN design.junction.navigation_level_id IS 'Required for junctions in NAVDER_ENU_3D_V1. Identifies the semantic navigable level in this exact Event Map Version; composite FK prevents cross-version references.';
COMMENT ON COLUMN design.path_segment.navigation_level_id IS 'Required for ordinary path segments in NAVDER_ENU_3D_V1. NULL is reserved for segments explicitly assigned to exactly one ramp, flight or escalator transition; composite FK prevents cross-version references.';
COMMENT ON COLUMN design.path_connector.navigation_level_id IS 'Navigation level of this graph access/connection point. Required for NAVDER_ENU_3D_V1; composite FK prevents cross-version membership.';
COMMENT ON COLUMN design.zone_connector.navigation_level_id IS 'Navigation level of this individual zone access point. A zone may have connectors on multiple levels and therefore has no single navigation_level_id.';
COMMENT ON COLUMN design.terminus.navigation_level_id IS 'Navigation level of this graph endpoint. Required for NAVDER_ENU_3D_V1; composite FK prevents cross-version membership.';

CREATE FUNCTION design.guard_enu_navigation_level_membership()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text; v_has_transition boolean;
BEGIN
  -- Cross-table exclusivity is enforced by the shared membership-claim ledger.
  IF NEW.event_map_version_id IS NULL THEN
    IF NEW.navigation_level_id IS NOT NULL THEN
      RAISE EXCEPTION 'Legacy/unversioned components cannot be assigned a NAVDER navigation level' USING ERRCODE='check_violation';
    END IF;
    RETURN NEW;
  END IF;
  SELECT geometry_contract_version INTO v_contract
    FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract IS DISTINCT FROM 'NAVDER_ENU_3D_V1' THEN
    IF NEW.navigation_level_id IS NOT NULL THEN
      RAISE EXCEPTION 'Navigation-level membership is only supported for NAVDER_ENU_3D_V1 Event Map Versions' USING ERRCODE='check_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_TABLE_NAME IN ('junction','path_connector','zone_connector','terminus') AND NEW.navigation_level_id IS NULL THEN
    RAISE EXCEPTION 'Every junction, path connector, zone connector and terminus in a NAVDER_ENU_3D_V1 Event Map Version requires a navigation level' USING ERRCODE='check_violation';
  END IF;
  IF TG_TABLE_NAME='path_segment' AND NEW.navigation_level_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM design.ramp_path_segment r WHERE r.event_map_version_id=NEW.event_map_version_id AND r.path_segment_id=NEW.path_segment_id
      UNION ALL SELECT 1 FROM design.flight_path_segment f WHERE f.event_map_version_id=NEW.event_map_version_id AND f.path_segment_id=NEW.path_segment_id
      UNION ALL SELECT 1 FROM design.escalator_path_segment e WHERE e.event_map_version_id=NEW.event_map_version_id AND e.path_segment_id=NEW.path_segment_id
    ) INTO v_has_transition;
    IF v_has_transition THEN
      RAISE EXCEPTION 'A vertical-transition path segment cannot also belong to one navigation level' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER junction_navigation_level_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,navigation_level_id ON design.junction
FOR EACH ROW EXECUTE FUNCTION design.guard_enu_navigation_level_membership();
CREATE TRIGGER path_segment_navigation_level_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,navigation_level_id ON design.path_segment
FOR EACH ROW EXECUTE FUNCTION design.guard_enu_navigation_level_membership();
CREATE TRIGGER path_connector_navigation_level_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,navigation_level_id ON design.path_connector
FOR EACH ROW EXECUTE FUNCTION design.guard_enu_navigation_level_membership();
CREATE TRIGGER zone_connector_navigation_level_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,navigation_level_id ON design.zone_connector
FOR EACH ROW EXECUTE FUNCTION design.guard_enu_navigation_level_membership();
CREATE TRIGGER terminus_navigation_level_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,navigation_level_id ON design.terminus
FOR EACH ROW EXECUTE FUNCTION design.guard_enu_navigation_level_membership();

CREATE FUNCTION design.guard_navigation_level_profile()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text;
BEGIN
  SELECT geometry_contract_version INTO v_contract
    FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract IS DISTINCT FROM 'NAVDER_ENU_3D_V1' THEN
    RAISE EXCEPTION 'Navigation levels may only be authored in NAVDER_ENU_3D_V1 Event Map Versions' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER navigation_level_profile_guard BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id ON design.navigation_level
FOR EACH ROW EXECUTE FUNCTION design.guard_navigation_level_profile();

ALTER TABLE design.ramp ADD COLUMN from_navigation_level_id bigint, ADD COLUMN to_navigation_level_id bigint, ADD COLUMN allow_from_to boolean, ADD COLUMN allow_to_from boolean, ADD COLUMN accessibility_class text;
ALTER TABLE design.flight ADD COLUMN from_navigation_level_id bigint, ADD COLUMN to_navigation_level_id bigint, ADD COLUMN allow_from_to boolean, ADD COLUMN allow_to_from boolean, ADD COLUMN accessibility_class text;
ALTER TABLE design.escalator ADD COLUMN from_navigation_level_id bigint, ADD COLUMN to_navigation_level_id bigint, ADD COLUMN allow_from_to boolean, ADD COLUMN allow_to_from boolean, ADD COLUMN accessibility_class text;
ALTER TABLE design.ramp ADD COLUMN from_path_connector_id bigint, ADD COLUMN to_path_connector_id bigint, ADD COLUMN endpoint_tolerance_m numeric(12,6);
ALTER TABLE design.flight ADD COLUMN from_path_connector_id bigint, ADD COLUMN to_path_connector_id bigint, ADD COLUMN endpoint_tolerance_m numeric(12,6);
ALTER TABLE design.escalator ADD COLUMN from_path_connector_id bigint, ADD COLUMN to_path_connector_id bigint, ADD COLUMN endpoint_tolerance_m numeric(12,6);
ALTER TABLE design.ramp ADD CONSTRAINT ramp_landing_fk_from FOREIGN KEY(event_map_version_id,from_navigation_level_id,from_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.ramp ADD CONSTRAINT ramp_landing_fk_to FOREIGN KEY(event_map_version_id,to_navigation_level_id,to_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.flight ADD CONSTRAINT flight_landing_fk_from FOREIGN KEY(event_map_version_id,from_navigation_level_id,from_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.flight ADD CONSTRAINT flight_landing_fk_to FOREIGN KEY(event_map_version_id,to_navigation_level_id,to_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.escalator ADD CONSTRAINT escalator_landing_fk_from FOREIGN KEY(event_map_version_id,from_navigation_level_id,from_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.escalator ADD CONSTRAINT escalator_landing_fk_to FOREIGN KEY(event_map_version_id,to_navigation_level_id,to_path_connector_id) REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.ramp ADD CONSTRAINT ramp_landing_tolerance_ck CHECK(endpoint_tolerance_m IS NULL OR (endpoint_tolerance_m>0 AND endpoint_tolerance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)));
ALTER TABLE design.flight ADD CONSTRAINT flight_landing_tolerance_ck CHECK(endpoint_tolerance_m IS NULL OR (endpoint_tolerance_m>0 AND endpoint_tolerance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)));
ALTER TABLE design.escalator ADD CONSTRAINT escalator_landing_tolerance_ck CHECK(endpoint_tolerance_m IS NULL OR (endpoint_tolerance_m>0 AND endpoint_tolerance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)));
ALTER TABLE design.ramp ADD CONSTRAINT ramp_direction_ck CHECK((allow_from_to IS NULL)=(allow_to_from IS NULL) AND (allow_from_to IS NULL OR allow_from_to OR allow_to_from));
ALTER TABLE design.flight ADD CONSTRAINT flight_direction_ck CHECK((allow_from_to IS NULL)=(allow_to_from IS NULL) AND (allow_from_to IS NULL OR allow_from_to OR allow_to_from));
ALTER TABLE design.escalator ADD CONSTRAINT escalator_direction_ck CHECK((allow_from_to IS NULL)=(allow_to_from IS NULL) AND (allow_from_to IS NULL OR allow_from_to OR allow_to_from));
ALTER TABLE design.ramp ADD CONSTRAINT ramp_level_pair_ck CHECK((from_navigation_level_id IS NULL)=(to_navigation_level_id IS NULL) AND (from_navigation_level_id IS NULL OR from_navigation_level_id<>to_navigation_level_id));
ALTER TABLE design.flight ADD CONSTRAINT flight_level_pair_ck CHECK((from_navigation_level_id IS NULL)=(to_navigation_level_id IS NULL) AND (from_navigation_level_id IS NULL OR from_navigation_level_id<>to_navigation_level_id));
ALTER TABLE design.escalator ADD CONSTRAINT escalator_level_pair_ck CHECK((from_navigation_level_id IS NULL)=(to_navigation_level_id IS NULL) AND (from_navigation_level_id IS NULL OR from_navigation_level_id<>to_navigation_level_id));
ALTER TABLE design.ramp ADD CONSTRAINT ramp_from_level_fk FOREIGN KEY(event_map_version_id,from_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.ramp ADD CONSTRAINT ramp_to_level_fk FOREIGN KEY(event_map_version_id,to_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.flight ADD CONSTRAINT flight_from_level_fk FOREIGN KEY(event_map_version_id,from_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.flight ADD CONSTRAINT flight_to_level_fk FOREIGN KEY(event_map_version_id,to_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.escalator ADD CONSTRAINT escalator_from_level_fk FOREIGN KEY(event_map_version_id,from_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE design.escalator ADD CONSTRAINT escalator_to_level_fk FOREIGN KEY(event_map_version_id,to_navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT;

CREATE FUNCTION design.guard_transition_navigation_levels()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text;
BEGIN
  SELECT geometry_contract_version INTO v_contract
    FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract='NAVDER_ENU_3D_V1' AND
     (NEW.from_navigation_level_id IS NULL OR NEW.to_navigation_level_id IS NULL
      OR NEW.allow_from_to IS NULL OR NEW.allow_to_from IS NULL
      OR NEW.from_path_connector_id IS NULL OR NEW.to_path_connector_id IS NULL
      OR NEW.endpoint_tolerance_m IS NULL) THEN
    RAISE EXCEPTION 'New ENU ramps, flights and escalators require from/to levels, landing connectors, endpoint tolerance and explicit direction permissions' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER ramp_navigation_levels_guard BEFORE INSERT OR UPDATE OF from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,event_map_id,event_map_version_id ON design.ramp FOR EACH ROW EXECUTE FUNCTION design.guard_transition_navigation_levels();
CREATE TRIGGER flight_navigation_levels_guard BEFORE INSERT OR UPDATE OF from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,event_map_id,event_map_version_id ON design.flight FOR EACH ROW EXECUTE FUNCTION design.guard_transition_navigation_levels();
CREATE TRIGGER escalator_navigation_levels_guard BEFORE INSERT OR UPDATE OF from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,event_map_id,event_map_version_id ON design.escalator FOR EACH ROW EXECUTE FUNCTION design.guard_transition_navigation_levels();

CREATE TABLE design.ramp_path_segment (
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL, ramp_id bigint NOT NULL, path_segment_id bigint NOT NULL, sequence_no integer NOT NULL,
    PRIMARY KEY(event_map_version_id,ramp_id,path_segment_id), UNIQUE(event_map_version_id,ramp_id,sequence_no),
    CONSTRAINT ramp_path_segment_sequence_ck CHECK(sequence_no>0),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,ramp_id) REFERENCES design.ramp(event_map_version_id,ramp_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_segment_id) REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE TABLE design.flight_path_segment (
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL, flight_id bigint NOT NULL, path_segment_id bigint NOT NULL, sequence_no integer NOT NULL,
    PRIMARY KEY(event_map_version_id,flight_id,path_segment_id), UNIQUE(event_map_version_id,flight_id,sequence_no),
    CONSTRAINT flight_path_segment_sequence_ck CHECK(sequence_no>0),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,flight_id) REFERENCES design.flight(event_map_version_id,flight_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_segment_id) REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE TABLE design.escalator_path_segment (
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL, escalator_id bigint NOT NULL, path_segment_id bigint NOT NULL, sequence_no integer NOT NULL,
    PRIMARY KEY(event_map_version_id,escalator_id,path_segment_id), UNIQUE(event_map_version_id,escalator_id,sequence_no),
    CONSTRAINT escalator_path_segment_sequence_ck CHECK(sequence_no>0),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,escalator_id) REFERENCES design.escalator(event_map_version_id,escalator_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_segment_id) REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

-- One authoritative claim row per versioned path segment. This unique key, not
-- an application advisory-lock convention, serialises conflicting writers even
-- when they issue direct INSERT/UPDATE statements under READ COMMITTED.
CREATE TABLE design.path_segment_membership_claim (
    event_map_version_id bigint NOT NULL,
    path_segment_id bigint NOT NULL,
    membership_kind text NOT NULL,
    transition_id bigint,
    navigation_level_id bigint,
    PRIMARY KEY(event_map_version_id,path_segment_id),
    CONSTRAINT path_segment_membership_kind_ck CHECK(membership_kind IN ('ORDINARY','RAMP','FLIGHT','ESCALATOR')),
    CONSTRAINT path_segment_membership_shape_ck CHECK(
      (membership_kind='ORDINARY' AND transition_id IS NULL AND navigation_level_id IS NOT NULL)
      OR
      (membership_kind IN ('RAMP','FLIGHT','ESCALATOR') AND transition_id IS NOT NULL AND navigation_level_id IS NULL)
    ),
    CONSTRAINT path_segment_membership_path_fk FOREIGN KEY(event_map_version_id,path_segment_id)
      REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE CASCADE,
    CONSTRAINT path_segment_membership_level_fk FOREIGN KEY(event_map_version_id,navigation_level_id)
      REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
COMMENT ON TABLE design.path_segment_membership_claim IS 'Database-owned exclusive membership ledger. The primary key permits exactly one ordinary navigation-level claim or one ramp/flight/escalator claim per Event Map Version path segment. SECURITY DEFINER row triggers maintain it for all DML writers.';

CREATE TABLE design.elevator_stop (
    elevator_stop_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL, elevator_id bigint NOT NULL,
    navigation_level_id bigint NOT NULL, path_connector_id bigint NOT NULL, stop_sequence integer NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(event_map_version_id,elevator_id,navigation_level_id),
    UNIQUE(event_map_version_id,elevator_id,stop_sequence),
    UNIQUE(event_map_version_id,elevator_stop_id),
    UNIQUE(event_map_version_id,elevator_id,elevator_stop_id),
    CONSTRAINT elevator_stop_sequence_ck CHECK(stop_sequence>0),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,elevator_id) REFERENCES design.elevator(event_map_version_id,elevator_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,navigation_level_id) REFERENCES design.navigation_level(event_map_version_id,navigation_level_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_connector_id) REFERENCES design.path_connector(event_map_version_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT elevator_stop_connector_level_fk FOREIGN KEY(event_map_version_id,navigation_level_id,path_connector_id)
      REFERENCES design.path_connector(event_map_version_id,navigation_level_id,path_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE TABLE design.elevator_stop_connection (
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL, elevator_id bigint NOT NULL,
    from_stop_id bigint NOT NULL, to_stop_id bigint NOT NULL,
    allow_from_to boolean NOT NULL, allow_to_from boolean NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(event_map_version_id,elevator_id,from_stop_id,to_stop_id),
    CONSTRAINT elevator_stop_connection_distinct_ck CHECK(from_stop_id<>to_stop_id),
    CONSTRAINT elevator_stop_connection_direction_ck CHECK(allow_from_to OR allow_to_from),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,elevator_id) REFERENCES design.elevator(event_map_version_id,elevator_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,elevator_id,from_stop_id) REFERENCES design.elevator_stop(event_map_version_id,elevator_id,elevator_stop_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,elevator_id,to_stop_id) REFERENCES design.elevator_stop(event_map_version_id,elevator_id,elevator_stop_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

-- Claim helper: the unique key is the concurrency primitive. If another
-- transaction is inserting the competing claim, PostgreSQL waits on the unique
-- index. After it resolves, this INSERT either succeeds or reports the conflict.
CREATE FUNCTION design.claim_path_segment_membership(
  p_event_map_version_id bigint,
  p_path_segment_id bigint,
  p_membership_kind text,
  p_transition_id bigint,
  p_navigation_level_id bigint
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog
AS $fn$
DECLARE v_rows integer; v_kind text; v_transition_id bigint; v_level_id bigint;
BEGIN
  INSERT INTO design.path_segment_membership_claim(
    event_map_version_id,path_segment_id,membership_kind,transition_id,navigation_level_id
  ) VALUES (
    p_event_map_version_id,p_path_segment_id,p_membership_kind,p_transition_id,p_navigation_level_id
  )
  ON CONFLICT(event_map_version_id,path_segment_id) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows=0 THEN
    SELECT membership_kind,transition_id,navigation_level_id
      INTO v_kind,v_transition_id,v_level_id
      FROM design.path_segment_membership_claim
     WHERE event_map_version_id=p_event_map_version_id AND path_segment_id=p_path_segment_id;
    IF NOT FOUND OR v_kind IS DISTINCT FROM p_membership_kind
       OR v_transition_id IS DISTINCT FROM p_transition_id
       OR v_level_id IS DISTINCT FROM p_navigation_level_id THEN
      RAISE EXCEPTION 'Path segment % in Event Map Version % already has a conflicting ordinary/transition membership claim',
        p_path_segment_id,p_event_map_version_id USING ERRCODE='unique_violation';
    END IF;
  END IF;
END;
$fn$;

CREATE FUNCTION design.sync_ordinary_path_segment_membership_claim()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog
AS $fn$
BEGIN
  IF TG_OP IN ('UPDATE','DELETE') AND OLD.event_map_version_id IS NOT NULL THEN
    DELETE FROM design.path_segment_membership_claim
     WHERE event_map_version_id=OLD.event_map_version_id
       AND path_segment_id=OLD.path_segment_id
       AND membership_kind='ORDINARY';
  END IF;
  IF TG_OP<>'DELETE' AND NEW.event_map_version_id IS NOT NULL AND NEW.navigation_level_id IS NOT NULL THEN
    PERFORM design.claim_path_segment_membership(
      NEW.event_map_version_id,NEW.path_segment_id,'ORDINARY',NULL,NEW.navigation_level_id
    );
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$fn$;

CREATE FUNCTION design.sync_transition_path_segment_membership_claim()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog
AS $fn$
DECLARE v_kind text; v_transition_id bigint;
BEGIN
  IF TG_TABLE_NAME='ramp_path_segment' THEN
    v_kind:='RAMP';
  ELSIF TG_TABLE_NAME='flight_path_segment' THEN
    v_kind:='FLIGHT';
  ELSE
    v_kind:='ESCALATOR';
  END IF;
  IF TG_OP IN ('UPDATE','DELETE') THEN
    IF v_kind='RAMP' THEN v_transition_id:=OLD.ramp_id;
    ELSIF v_kind='FLIGHT' THEN v_transition_id:=OLD.flight_id;
    ELSE v_transition_id:=OLD.escalator_id; END IF;
    DELETE FROM design.path_segment_membership_claim
     WHERE event_map_version_id=OLD.event_map_version_id
       AND path_segment_id=OLD.path_segment_id
       AND membership_kind=v_kind AND transition_id=v_transition_id;
  END IF;
  IF TG_OP<>'DELETE' THEN
    IF v_kind='RAMP' THEN v_transition_id:=NEW.ramp_id;
    ELSIF v_kind='FLIGHT' THEN v_transition_id:=NEW.flight_id;
    ELSE v_transition_id:=NEW.escalator_id; END IF;
    PERFORM design.claim_path_segment_membership(
      NEW.event_map_version_id,NEW.path_segment_id,v_kind,v_transition_id,NULL
    );
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$fn$;

-- Ordinary membership claims are synchronized for every row insertion,
-- every change to navigation_level_id, and every row deletion. Keep the
-- UPDATE OF column list narrow: unrelated path-segment edits do not churn claims.
CREATE TRIGGER zzzz_path_segment_membership_claim_guard
AFTER INSERT OR DELETE OR UPDATE OF navigation_level_id
ON design.path_segment
FOR EACH ROW
EXECUTE FUNCTION design.sync_ordinary_path_segment_membership_claim();
COMMENT ON TRIGGER zzzz_path_segment_membership_claim_guard ON design.path_segment IS
  'Maintains the ORDINARY path-segment membership ledger claim after INSERT, UPDATE OF navigation_level_id, and DELETE.';
CREATE TRIGGER zzzz_ramp_path_segment_membership_claim_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.ramp_path_segment FOR EACH ROW EXECUTE FUNCTION design.sync_transition_path_segment_membership_claim();
CREATE TRIGGER zzzz_flight_path_segment_membership_claim_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.flight_path_segment FOR EACH ROW EXECUTE FUNCTION design.sync_transition_path_segment_membership_claim();
CREATE TRIGGER zzzz_escalator_path_segment_membership_claim_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.escalator_path_segment FOR EACH ROW EXECUTE FUNCTION design.sync_transition_path_segment_membership_claim();

CREATE FUNCTION design.guard_transition_segment_exclusivity()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v boolean; v_level_id bigint; v_contract text; v_segment_path_id bigint; v_expected_path_id bigint;
BEGIN
  SELECT ps.navigation_level_id,ps.path_id,emv.geometry_contract_version
    INTO v_level_id,v_segment_path_id,v_contract
    FROM design.path_segment ps
    JOIN design.event_map_version emv ON emv.event_map_id=ps.event_map_id AND emv.event_map_version_id=ps.event_map_version_id
   WHERE ps.event_map_version_id=NEW.event_map_version_id AND ps.path_segment_id=NEW.path_segment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Transition association requires a path segment in the same Event Map Version' USING ERRCODE='foreign_key_violation';
  END IF;
  IF v_contract IS DISTINCT FROM 'NAVDER_ENU_3D_V1' THEN
    RAISE EXCEPTION 'Vertical-transition path segment associations are only supported for NAVDER_ENU_3D_V1 Event Map Versions' USING ERRCODE='check_violation';
  END IF;
  IF v_level_id IS NOT NULL THEN
    RAISE EXCEPTION 'A path segment assigned to a vertical transition must not also reference one navigation level' USING ERRCODE='check_violation';
  END IF;

  IF TG_TABLE_NAME='ramp_path_segment' THEN
    SELECT pc.path_id INTO v_expected_path_id FROM design.ramp r
      JOIN design.traversal_path tp ON tp.event_map_version_id=r.event_map_version_id AND tp.traversal_path_id=r.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE r.event_map_version_id=NEW.event_map_version_id AND r.ramp_id=NEW.ramp_id;
  ELSIF TG_TABLE_NAME='flight_path_segment' THEN
    SELECT pc.path_id INTO v_expected_path_id FROM design.flight f
      JOIN design.staircase st ON st.event_map_version_id=f.event_map_version_id AND st.staircase_id=f.staircase_id
      JOIN design.traversal_path tp ON tp.event_map_version_id=st.event_map_version_id AND tp.traversal_path_id=st.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE f.event_map_version_id=NEW.event_map_version_id AND f.flight_id=NEW.flight_id;
  ELSE
    SELECT pc.path_id INTO v_expected_path_id FROM design.escalator e
      JOIN design.traversal_path tp ON tp.event_map_version_id=e.event_map_version_id AND tp.traversal_path_id=e.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE e.event_map_version_id=NEW.event_map_version_id AND e.escalator_id=NEW.escalator_id;
  END IF;
  IF v_expected_path_id IS NULL OR v_segment_path_id IS DISTINCT FROM v_expected_path_id THEN
    RAISE EXCEPTION 'A transition path segment must belong to the design.path containing that transition''s from/to landing connectors' USING ERRCODE='check_violation';
  END IF;
  IF TG_TABLE_NAME<>'ramp_path_segment' THEN
    SELECT EXISTS(SELECT 1 FROM design.ramp_path_segment WHERE event_map_version_id=NEW.event_map_version_id AND path_segment_id=NEW.path_segment_id) INTO v;
    IF v THEN RAISE EXCEPTION 'Path segment is already assigned to a ramp transition' USING ERRCODE='unique_violation'; END IF;
  END IF;
  IF TG_TABLE_NAME<>'flight_path_segment' THEN
    SELECT EXISTS(SELECT 1 FROM design.flight_path_segment WHERE event_map_version_id=NEW.event_map_version_id AND path_segment_id=NEW.path_segment_id) INTO v;
    IF v THEN RAISE EXCEPTION 'Path segment is already assigned to a staircase flight' USING ERRCODE='unique_violation'; END IF;
  END IF;
  IF TG_TABLE_NAME<>'escalator_path_segment' THEN
    SELECT EXISTS(SELECT 1 FROM design.escalator_path_segment WHERE event_map_version_id=NEW.event_map_version_id AND path_segment_id=NEW.path_segment_id) INTO v;
    IF v THEN RAISE EXCEPTION 'Path segment is already assigned to an escalator transition' USING ERRCODE='unique_violation'; END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER ramp_path_segment_exclusive_guard BEFORE INSERT OR UPDATE ON design.ramp_path_segment FOR EACH ROW EXECUTE FUNCTION design.guard_transition_segment_exclusivity();
CREATE TRIGGER flight_path_segment_exclusive_guard BEFORE INSERT OR UPDATE ON design.flight_path_segment FOR EACH ROW EXECUTE FUNCTION design.guard_transition_segment_exclusivity();
CREATE TRIGGER escalator_path_segment_exclusive_guard BEFORE INSERT OR UPDATE ON design.escalator_path_segment FOR EACH ROW EXECUTE FUNCTION design.guard_transition_segment_exclusivity();

-- Database-level 3D transition validation. Landing connectors are explicit
-- graph anchors on from/to levels. Their geometry is the relational landing
-- reference; the Studio API additionally validates walkable-surface fit.
CREATE FUNCTION design.validate_transition_geometry_for_parent(
  p_version bigint, p_type text, p_id bigint
) RETURNS void
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_version bigint := p_version; v_type text := p_type; v_id bigint := p_id;
  v_from_level bigint; v_to_level bigint; v_from_connector bigint; v_to_connector bigint;
  v_tolerance numeric; v_expected_path_id bigint;
  v_from_geom public.geometry; v_to_geom public.geometry;
  v_from_connector_level bigint; v_to_connector_level bigint; v_from_path_id bigint; v_to_path_id bigint;
  v_segment record; v_previous_end public.geometry; v_first_start public.geometry; v_last_end public.geometry;
  v_expected_sequence integer := 1; v_expected_path_sequence integer; v_count integer := 0;
BEGIN
  IF v_type='RAMP' THEN
    SELECT r.from_navigation_level_id,r.to_navigation_level_id,r.from_path_connector_id,r.to_path_connector_id,r.endpoint_tolerance_m,pc.path_id
      INTO v_from_level,v_to_level,v_from_connector,v_to_connector,v_tolerance,v_expected_path_id
      FROM design.ramp r JOIN design.traversal_path tp ON tp.event_map_version_id=r.event_map_version_id AND tp.traversal_path_id=r.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE r.event_map_version_id=v_version AND r.ramp_id=v_id;
  ELSIF v_type='FLIGHT' THEN
    SELECT f.from_navigation_level_id,f.to_navigation_level_id,f.from_path_connector_id,f.to_path_connector_id,f.endpoint_tolerance_m,pc.path_id
      INTO v_from_level,v_to_level,v_from_connector,v_to_connector,v_tolerance,v_expected_path_id
      FROM design.flight f JOIN design.staircase st ON st.event_map_version_id=f.event_map_version_id AND st.staircase_id=f.staircase_id
      JOIN design.traversal_path tp ON tp.event_map_version_id=st.event_map_version_id AND tp.traversal_path_id=st.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE f.event_map_version_id=v_version AND f.flight_id=v_id;
  ELSE
    SELECT e.from_navigation_level_id,e.to_navigation_level_id,e.from_path_connector_id,e.to_path_connector_id,e.endpoint_tolerance_m,pc.path_id
      INTO v_from_level,v_to_level,v_from_connector,v_to_connector,v_tolerance,v_expected_path_id
      FROM design.escalator e JOIN design.traversal_path tp ON tp.event_map_version_id=e.event_map_version_id AND tp.traversal_path_id=e.traversal_path_id
      JOIN design.path_connector pc ON pc.event_map_version_id=tp.event_map_version_id AND pc.path_connector_id=tp.path_connector_id
     WHERE e.event_map_version_id=v_version AND e.escalator_id=v_id;
  END IF;
  IF NOT FOUND THEN RETURN; END IF; -- parent removed in the same transaction
  IF v_from_connector IS NULL OR v_to_connector IS NULL OR v_tolerance IS NULL THEN
    RAISE EXCEPTION 'ENU transition requires explicit from/to landing connectors and endpoint tolerance' USING ERRCODE='check_violation';
  END IF;
  SELECT geometry,navigation_level_id,path_id INTO v_from_geom,v_from_connector_level,v_from_path_id FROM design.path_connector WHERE event_map_version_id=v_version AND path_connector_id=v_from_connector;
  SELECT geometry,navigation_level_id,path_id INTO v_to_geom,v_to_connector_level,v_to_path_id FROM design.path_connector WHERE event_map_version_id=v_version AND path_connector_id=v_to_connector;
  IF v_from_geom IS NULL OR v_to_geom IS NULL OR v_from_path_id IS DISTINCT FROM v_to_path_id OR v_from_path_id IS DISTINCT FROM v_expected_path_id OR v_from_connector_level IS DISTINCT FROM v_from_level OR v_to_connector_level IS DISTINCT FROM v_to_level THEN
    RAISE EXCEPTION 'Transition landing connectors must have geometry and match their declared from/to navigation levels' USING ERRCODE='check_violation';
  END IF;

  IF v_type='RAMP' THEN
    FOR v_segment IN SELECT ps.geometry,x.sequence_no,ps.sequence_no AS path_sequence_no FROM design.ramp_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id WHERE x.event_map_version_id=v_version AND x.ramp_id=v_id ORDER BY x.sequence_no LOOP
      v_count:=v_count+1;
      IF v_segment.sequence_no<>v_expected_sequence THEN RAISE EXCEPTION 'Transition association sequence must be contiguous from 1' USING ERRCODE='check_violation'; END IF;
      IF v_segment.geometry IS NULL OR ST_SRID(v_segment.geometry)<>0 OR ST_NDims(v_segment.geometry)<>3 OR ST_IsEmpty(v_segment.geometry) OR GeometryType(v_segment.geometry)<>'LINESTRING' THEN RAISE EXCEPTION 'Transition segments require non-empty ENU 3D LineString geometry' USING ERRCODE='check_violation'; END IF;
      IF v_count=1 THEN
        v_first_start:=ST_StartPoint(v_segment.geometry);
        v_expected_path_sequence:=v_segment.path_sequence_no+1;
      ELSE
        IF v_segment.path_sequence_no<>v_expected_path_sequence THEN
          RAISE EXCEPTION 'Transition path segments must occupy one contiguous design.path.sequence_no range with no ordinary or other transition segment interleaved' USING ERRCODE='check_violation';
        END IF;
        v_expected_path_sequence:=v_expected_path_sequence+1;
        IF ST_3DDistance(v_previous_end,ST_StartPoint(v_segment.geometry))>v_tolerance THEN RAISE EXCEPTION 'Consecutive transition segments are not 3D-continuous within endpoint_tolerance_m' USING ERRCODE='check_violation'; END IF;
      END IF;
      v_previous_end:=ST_EndPoint(v_segment.geometry); v_last_end:=v_previous_end; v_expected_sequence:=v_expected_sequence+1;
    END LOOP;
  ELSIF v_type='FLIGHT' THEN
    FOR v_segment IN SELECT ps.geometry,x.sequence_no,ps.sequence_no AS path_sequence_no FROM design.flight_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id WHERE x.event_map_version_id=v_version AND x.flight_id=v_id ORDER BY x.sequence_no LOOP
      v_count:=v_count+1;
      IF v_segment.sequence_no<>v_expected_sequence THEN RAISE EXCEPTION 'Transition association sequence must be contiguous from 1' USING ERRCODE='check_violation'; END IF;
      IF v_segment.geometry IS NULL OR ST_SRID(v_segment.geometry)<>0 OR ST_NDims(v_segment.geometry)<>3 OR ST_IsEmpty(v_segment.geometry) OR GeometryType(v_segment.geometry)<>'LINESTRING' THEN RAISE EXCEPTION 'Transition segments require non-empty ENU 3D LineString geometry' USING ERRCODE='check_violation'; END IF;
      IF v_count=1 THEN
        v_first_start:=ST_StartPoint(v_segment.geometry);
        v_expected_path_sequence:=v_segment.path_sequence_no+1;
      ELSE
        IF v_segment.path_sequence_no<>v_expected_path_sequence THEN
          RAISE EXCEPTION 'Transition path segments must occupy one contiguous design.path.sequence_no range with no ordinary or other transition segment interleaved' USING ERRCODE='check_violation';
        END IF;
        v_expected_path_sequence:=v_expected_path_sequence+1;
        IF ST_3DDistance(v_previous_end,ST_StartPoint(v_segment.geometry))>v_tolerance THEN RAISE EXCEPTION 'Consecutive transition segments are not 3D-continuous within endpoint_tolerance_m' USING ERRCODE='check_violation'; END IF;
      END IF;
      v_previous_end:=ST_EndPoint(v_segment.geometry); v_last_end:=v_previous_end; v_expected_sequence:=v_expected_sequence+1;
    END LOOP;
  ELSE
    FOR v_segment IN SELECT ps.geometry,x.sequence_no,ps.sequence_no AS path_sequence_no FROM design.escalator_path_segment x JOIN design.path_segment ps ON ps.event_map_version_id=x.event_map_version_id AND ps.path_segment_id=x.path_segment_id WHERE x.event_map_version_id=v_version AND x.escalator_id=v_id ORDER BY x.sequence_no LOOP
      v_count:=v_count+1;
      IF v_segment.sequence_no<>v_expected_sequence THEN RAISE EXCEPTION 'Transition association sequence must be contiguous from 1' USING ERRCODE='check_violation'; END IF;
      IF v_segment.geometry IS NULL OR ST_SRID(v_segment.geometry)<>0 OR ST_NDims(v_segment.geometry)<>3 OR ST_IsEmpty(v_segment.geometry) OR GeometryType(v_segment.geometry)<>'LINESTRING' THEN RAISE EXCEPTION 'Transition segments require non-empty ENU 3D LineString geometry' USING ERRCODE='check_violation'; END IF;
      IF v_count=1 THEN
        v_first_start:=ST_StartPoint(v_segment.geometry);
        v_expected_path_sequence:=v_segment.path_sequence_no+1;
      ELSE
        IF v_segment.path_sequence_no<>v_expected_path_sequence THEN
          RAISE EXCEPTION 'Transition path segments must occupy one contiguous design.path.sequence_no range with no ordinary or other transition segment interleaved' USING ERRCODE='check_violation';
        END IF;
        v_expected_path_sequence:=v_expected_path_sequence+1;
        IF ST_3DDistance(v_previous_end,ST_StartPoint(v_segment.geometry))>v_tolerance THEN RAISE EXCEPTION 'Consecutive transition segments are not 3D-continuous within endpoint_tolerance_m' USING ERRCODE='check_violation'; END IF;
      END IF;
      v_previous_end:=ST_EndPoint(v_segment.geometry); v_last_end:=v_previous_end; v_expected_sequence:=v_expected_sequence+1;
    END LOOP;
  END IF;
  IF v_count=0 THEN RAISE EXCEPTION 'Every ENU ramp, flight and escalator requires at least one associated transition path segment' USING ERRCODE='check_violation'; END IF;
  IF ST_3DDistance(v_first_start,v_from_geom)>v_tolerance OR ST_3DDistance(v_last_end,v_to_geom)>v_tolerance THEN
    RAISE EXCEPTION 'Transition 3D start/end positions must match the declared from/to landing connectors within endpoint_tolerance_m' USING ERRCODE='check_violation';
  END IF;
  RETURN;
END;
$fn$;

-- Deferred wrapper validates the current parent and, on reassignment, both
-- affected parents. The old parent is checked after the association has moved,
-- so it cannot be left with an incomplete or empty transition unnoticed.
CREATE FUNCTION design.validate_transition_geometry()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE
  v_type text; v_old_id bigint; v_new_id bigint;
  v_old_version bigint; v_new_version bigint;
BEGIN
  IF TG_TABLE_NAME IN ('ramp','ramp_path_segment') THEN
    v_type := 'RAMP';
  ELSIF TG_TABLE_NAME IN ('flight','flight_path_segment') THEN
    v_type := 'FLIGHT';
  ELSE
    v_type := 'ESCALATOR';
  END IF;

  IF TG_OP IN ('UPDATE','DELETE') THEN
    v_old_version := OLD.event_map_version_id;
    IF v_type='RAMP' THEN v_old_id:=OLD.ramp_id;
    ELSIF v_type='FLIGHT' THEN v_old_id:=OLD.flight_id;
    ELSE v_old_id:=OLD.escalator_id; END IF;
    PERFORM design.validate_transition_geometry_for_parent(v_old_version,v_type,v_old_id);
  END IF;

  IF TG_OP IN ('INSERT','UPDATE') THEN
    v_new_version := NEW.event_map_version_id;
    IF v_type='RAMP' THEN v_new_id:=NEW.ramp_id;
    ELSIF v_type='FLIGHT' THEN v_new_id:=NEW.flight_id;
    ELSE v_new_id:=NEW.escalator_id; END IF;
    IF TG_OP='INSERT'
       OR v_new_version IS DISTINCT FROM v_old_version
       OR v_new_id IS DISTINCT FROM v_old_id THEN
      PERFORM design.validate_transition_geometry_for_parent(v_new_version,v_type,v_new_id);
    END IF;
  END IF;

  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$fn$;
CREATE CONSTRAINT TRIGGER ramp_transition_geometry_deferred AFTER INSERT OR UPDATE ON design.ramp DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();
CREATE CONSTRAINT TRIGGER flight_transition_geometry_deferred AFTER INSERT OR UPDATE ON design.flight DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();
CREATE CONSTRAINT TRIGGER escalator_transition_geometry_deferred AFTER INSERT OR UPDATE ON design.escalator DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();
CREATE CONSTRAINT TRIGGER ramp_transition_segments_geometry_deferred AFTER INSERT OR UPDATE OR DELETE ON design.ramp_path_segment DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();
CREATE CONSTRAINT TRIGGER flight_transition_segments_geometry_deferred AFTER INSERT OR UPDATE OR DELETE ON design.flight_path_segment DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();
CREATE CONSTRAINT TRIGGER escalator_transition_segments_geometry_deferred AFTER INSERT OR UPDATE OR DELETE ON design.escalator_path_segment DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION design.validate_transition_geometry();

-- --------------------------- G. HAZARDS -------------------------------------
CREATE TABLE design.hazard (
    hazard_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    event_id bigint NOT NULL, event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL,
    map_component_identity_id bigint NOT NULL, name text NOT NULL, hazard_type text NOT NULL,
    description text, geometry public.geometry(PointZ,0) NOT NULL,
    notification_distance_m numeric(20,9) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(event_map_version_id,hazard_id),
    CONSTRAINT hazard_nonblank_ck CHECK(btrim(name)<>'' AND btrim(hazard_type)<>''),
    CONSTRAINT hazard_distance_ck CHECK(notification_distance_m>0 AND notification_distance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)),
    CONSTRAINT hazard_geometry_ck CHECK(ST_SRID(geometry)=0 AND ST_NDims(geometry)=3 AND NOT ST_IsEmpty(geometry)),
    FOREIGN KEY(event_id,event_map_id) REFERENCES design.event_map(event_id,event_map_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_id,map_component_identity_id) REFERENCES design.map_component_identity(event_map_id,map_component_identity_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX hazard_geometry_enu_gix ON design.hazard USING gist(geometry);
CREATE TABLE design.hazard_path (
    event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL,
    hazard_id bigint NOT NULL, path_segment_id bigint NOT NULL,
    measure_fraction numeric(12,9) NOT NULL,
    warn_a_to_b boolean NOT NULL, warn_b_to_a boolean NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(event_map_version_id,hazard_id,path_segment_id),
    CONSTRAINT hazard_path_measure_ck CHECK(measure_fraction BETWEEN 0 AND 1),
    CONSTRAINT hazard_path_direction_ck CHECK(warn_a_to_b OR warn_b_to_a),
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,hazard_id) REFERENCES design.hazard(event_map_version_id,hazard_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_segment_id) REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE FUNCTION design.guard_hazard_geometry_contract()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text;
BEGIN
  SELECT geometry_contract_version INTO v_contract FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract IS DISTINCT FROM 'NAVDER_ENU_3D_V1' THEN
    RAISE EXCEPTION 'Hazards and hazard-path associations require NAVDER_ENU_3D_V1 Event Map Version geometry contract' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER hazard_geometry_contract_guard BEFORE INSERT OR UPDATE ON design.hazard FOR EACH ROW EXECUTE FUNCTION design.guard_hazard_geometry_contract();
CREATE TRIGGER hazard_path_geometry_contract_guard BEFORE INSERT OR UPDATE ON design.hazard_path FOR EACH ROW EXECUTE FUNCTION design.guard_hazard_geometry_contract();

-- POIs are not assigned one navigation_level_id. Each versioned access edge
-- points to a level-classified connector; one POI may therefore have valid
-- access connectors on several levels. The database enforces same-version
-- geometry/level references; the Studio API checks physical reachability.
CREATE FUNCTION design.guard_poi_access_level_contract()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_contract text; v_poi_geometry public.geometry; v_connector_geometry public.geometry; v_level bigint;
BEGIN
  SELECT geometry_contract_version INTO v_contract FROM design.event_map_version
   WHERE event_map_id=NEW.event_map_id AND event_map_version_id=NEW.event_map_version_id;
  IF v_contract='NAVDER_ENU_3D_V1' THEN
    SELECT geometry INTO v_poi_geometry FROM design.poi WHERE event_map_version_id=NEW.event_map_version_id AND poi_id=NEW.poi_id;
    SELECT geometry,navigation_level_id INTO v_connector_geometry,v_level FROM design.path_connector WHERE event_map_version_id=NEW.event_map_version_id AND path_connector_id=NEW.path_connector_id;
    IF v_poi_geometry IS NULL OR v_connector_geometry IS NULL OR v_level IS NULL THEN
      RAISE EXCEPTION 'ENU POI access requires POI geometry and a level-classified path connector in the same Event Map Version' USING ERRCODE='check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER poi_path_connector_level_guard BEFORE INSERT OR UPDATE ON design.poi_path_connector FOR EACH ROW EXECUTE FUNCTION design.guard_poi_access_level_contract();

-- --------------------------- H. CROSSINGS -----------------------------------
CREATE TABLE design.crossing (
    crossing_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    event_id bigint NOT NULL, event_map_id bigint NOT NULL, event_map_version_id bigint NOT NULL,
    map_component_identity_id bigint NOT NULL, path_segment_id bigint NOT NULL,
    junction_a_id bigint NOT NULL, junction_b_id bigint NOT NULL,
    crossing_type text NOT NULL, endpoint_tolerance_m numeric(12,6) NOT NULL, direction_a_to_b_allowed boolean NOT NULL,
    direction_b_to_a_allowed boolean NOT NULL, description text,
    created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(event_map_version_id,crossing_id), UNIQUE(event_map_version_id,path_segment_id),
    CONSTRAINT crossing_endpoints_ck CHECK(junction_a_id<>junction_b_id),
    CONSTRAINT crossing_type_ck CHECK(btrim(crossing_type)<>''),
    CONSTRAINT crossing_endpoint_tolerance_ck CHECK(endpoint_tolerance_m>0 AND endpoint_tolerance_m NOT IN ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)),
    CONSTRAINT crossing_direction_ck CHECK(direction_a_to_b_allowed OR direction_b_to_a_allowed),
    FOREIGN KEY(event_id,event_map_id) REFERENCES design.event_map(event_id,event_map_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_id,event_map_version_id) REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_id,map_component_identity_id) REFERENCES design.map_component_identity(event_map_id,map_component_identity_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,path_segment_id) REFERENCES design.path_segment(event_map_version_id,path_segment_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,junction_a_id) REFERENCES design.junction(event_map_version_id,junction_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY(event_map_version_id,junction_b_id) REFERENCES design.junction(event_map_version_id,junction_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE FUNCTION design.validate_crossing_path_endpoints()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE g public.geometry; a public.geometry; b public.geometry;
        v_path_level_id bigint; v_a_level_id bigint; v_b_level_id bigint;
BEGIN
  SELECT geometry,navigation_level_id INTO g,v_path_level_id FROM design.path_segment WHERE event_map_version_id=NEW.event_map_version_id AND path_segment_id=NEW.path_segment_id;
  SELECT geometry,navigation_level_id INTO a,v_a_level_id FROM design.junction WHERE event_map_version_id=NEW.event_map_version_id AND junction_id=NEW.junction_a_id;
  SELECT geometry,navigation_level_id INTO b,v_b_level_id FROM design.junction WHERE event_map_version_id=NEW.event_map_version_id AND junction_id=NEW.junction_b_id;
  IF g IS NULL OR a IS NULL OR b IS NULL THEN
    RAISE EXCEPTION 'Crossing requires ENU geometry on its path segment and explicit A/B junctions' USING ERRCODE='check_violation';
  END IF;
  IF v_path_level_id IS NULL OR v_path_level_id IS DISTINCT FROM v_a_level_id OR v_path_level_id IS DISTINCT FROM v_b_level_id THEN
    RAISE EXCEPTION 'A crossing path segment and both A/B junctions must belong to the same navigation level' USING ERRCODE='check_violation';
  END IF;
  IF ST_3DDistance(ST_StartPoint(g),a)>NEW.endpoint_tolerance_m OR ST_3DDistance(ST_EndPoint(g),b)>NEW.endpoint_tolerance_m THEN
    RAISE EXCEPTION 'Crossing A/B junctions must match the path segment start/end within endpoint_tolerance_m' USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER crossing_endpoint_geometry_guard BEFORE INSERT OR UPDATE ON design.crossing
FOR EACH ROW EXECUTE FUNCTION design.validate_crossing_path_endpoints();

-- ------------------- I. COMPONENT IDENTITY / LIFECYCLE -----------------------
CREATE FUNCTION design.guard_m024_component_identity()
RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE v_event_map_id bigint; v_type text;
BEGIN
  SELECT event_map_id,component_type INTO v_event_map_id,v_type
  FROM design.map_component_identity WHERE map_component_identity_id=NEW.map_component_identity_id;
  IF NOT FOUND OR v_event_map_id IS DISTINCT FROM NEW.event_map_id OR v_type IS DISTINCT FROM TG_ARGV[0] THEN
    RAISE EXCEPTION 'Component identity must belong to this Event Map and have type %',TG_ARGV[0] USING ERRCODE='check_violation';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER navigation_level_identity_guard BEFORE INSERT OR UPDATE OF map_component_identity_id,event_map_id ON design.navigation_level FOR EACH ROW EXECUTE FUNCTION design.guard_m024_component_identity('NAVIGATION_LEVEL');
CREATE TRIGGER hazard_identity_guard BEFORE INSERT OR UPDATE OF map_component_identity_id,event_map_id ON design.hazard FOR EACH ROW EXECUTE FUNCTION design.guard_m024_component_identity('HAZARD');
CREATE TRIGGER crossing_identity_guard BEFORE INSERT OR UPDATE OF map_component_identity_id,event_map_id ON design.crossing FOR EACH ROW EXECUTE FUNCTION design.guard_m024_component_identity('CROSSING');

-- Reuse the established DRAFT-only Event Map Version guard. Every new versioned
-- table carries event_map_id/event_map_version_id so the existing function works.
DO $triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['navigation_level','ramp_path_segment','flight_path_segment','escalator_path_segment','elevator_stop','elevator_stop_connection','hazard','hazard_path','crossing'] LOOP
    EXECUTE format('CREATE TRIGGER event_map_version_content_guard BEFORE INSERT OR UPDATE OR DELETE ON design.%I FOR EACH ROW EXECUTE FUNCTION design.enforce_event_map_version_content_editable()',t);
  END LOOP;
END;
$triggers$;

-- Transition/path associations use explicit same-version FKs. Cross-table
-- exclusivity is enforced by path_segment_membership_claim's unique primary key.
-- SECURITY DEFINER triggers maintain that ledger for ordinary path-segment level
-- membership and for ramp/flight/escalator associations. Direct DML is therefore
-- safe under READ COMMITTED: conflicting concurrent INSERT/UPDATE operations
-- contend on the same unique index entry and cannot both commit. The Studio API
-- separately performs mandatory ordinary-path/transition graph validation before
-- approval; this is a server-side approval gate, not a Blender UI-only check.
CREATE UNIQUE INDEX ramp_path_segment_exclusive_uq ON design.ramp_path_segment(event_map_version_id,path_segment_id);
CREATE UNIQUE INDEX flight_path_segment_exclusive_uq ON design.flight_path_segment(event_map_version_id,path_segment_id);
CREATE UNIQUE INDEX escalator_path_segment_exclusive_uq ON design.escalator_path_segment(event_map_version_id,path_segment_id);

-- -------------------------- J. PERMISSIONS ----------------------------------
-- These are NOLOGIN capability roles. No login memberships are granted because
-- the actual Studio/API/worker login identities have not yet been confirmed.
DO $roles$
DECLARE r record;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='navder_geospatial_admin_rw') THEN
    CREATE ROLE navder_geospatial_admin_rw NOLOGIN;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='navder_asset_pipeline_rw') THEN
    CREATE ROLE navder_asset_pipeline_rw NOLOGIN;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='navder_studio_approval_executor') THEN
    CREATE ROLE navder_studio_approval_executor NOLOGIN;
  END IF;
  FOR r IN SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls
           FROM pg_roles WHERE rolname IN ('navder_geospatial_admin_rw','navder_asset_pipeline_rw','navder_studio_approval_executor') LOOP
    IF r.rolcanlogin OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls THEN
      RAISE EXCEPTION 'Capability role % must remain NOLOGIN and non-privileged; migration will not alter an existing role',r.rolname;
    END IF;
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM pg_auth_members m
    WHERE m.roleid IN (SELECT oid FROM pg_roles WHERE rolname IN ('navder_geospatial_admin_rw','navder_asset_pipeline_rw','navder_studio_approval_executor'))
       OR m.member IN (SELECT oid FROM pg_roles WHERE rolname IN ('navder_geospatial_admin_rw','navder_asset_pipeline_rw','navder_studio_approval_executor'))
  ) THEN
    RAISE EXCEPTION 'Capability roles already have memberships; review those memberships separately. Migration 024 will not add, remove or alter membership.';
  END IF;
END;
$roles$;

GRANT USAGE ON SCHEMA design TO navder_geospatial_admin_rw, navder_asset_pipeline_rw, navder_studio_approval_executor;
GRANT UPDATE(status) ON design.event_map_version TO navder_studio_approval_executor;
GRANT SELECT ON design.base_map,design.base_map_version TO navder_asset_pipeline_rw;
GRANT SELECT ON
  design.environment_representation,
  design.environment_representation_revision,
  design.environment_representation_revision_source
TO navder_asset_pipeline_rw;
GRANT SELECT,INSERT ON
  design.base_map_version_spatial_asset,
  design.base_map_version_spatial_asset_processing_run,
  design.base_map_version_spatial_asset_validation,
  design.environment_representation_revision_source
TO navder_asset_pipeline_rw;
GRANT SELECT ON design.base_map_version_spatial_asset_runtime_approval TO navder_asset_pipeline_rw;
GRANT SELECT,INSERT ON
  design.base_map_version_spatial_asset_runtime_approval,
  design.event_map_version_runtime_publication,
  design.event_map_version_runtime_publication_asset
TO navder_geospatial_admin_rw;
GRANT SELECT,INSERT ON
  design.environment_representation,
  design.environment_representation_revision,
  design.environment_representation_revision_source
TO navder_geospatial_admin_rw;
GRANT SELECT,INSERT ON
  design.environment_representation,
  design.environment_representation_revision,
  design.environment_representation_revision_source
TO navder_studio_design_rw;
GRANT SELECT ON
  design.base_map_version_transform_pipeline,
  design.base_map_version_transform_operation,
  design.base_map_version_transform_resource,
  design.base_map_version_transform_operation_resource,
  design.base_map_version_control_point,
  design.environment_representation,
  design.environment_representation_revision,
  design.environment_representation_revision_source,
  design.base_map_version_spatial_asset,
  design.base_map_version_spatial_asset_processing_run,
  design.base_map_version_spatial_asset_validation,
  design.base_map_version_spatial_asset_runtime_approval,
  design.event_map_version_runtime_publication,
  design.event_map_version_runtime_publication_asset
TO navder_studio_design_rw;
GRANT SELECT ON
  design.base_map_version_transform_pipeline,
  design.base_map_version_transform_operation,
  design.base_map_version_transform_resource,
  design.base_map_version_transform_operation_resource,
  design.base_map_version_control_point
TO navder_asset_pipeline_rw;
-- validate_event_map_enu_approval() is SECURITY INVOKER. Its SELECTs therefore
-- use the trusted API login's inherited navder_studio_design_rw privileges.
-- The approval capability itself contributes only UPDATE(status).
GRANT SELECT ON
  design.event_map_version,
  design.base_map_version,
  design.base_map_version_transform_pipeline,
  design.crossing,
  design.elevator,
  design.elevator_stop,
  design.elevator_stop_connection,
  design.escalator,
  design.escalator_path_segment,
  design.flight,
  design.flight_path_segment,
  design.junction,
  design.path_connector,
  design.path_endpoint,
  design.path_segment,
  design.poi,
  design.poi_path_connector,
  design.ramp,
  design.ramp_path_segment,
  design.staircase,
  design.terminus,
  design.traversal_path,
  design.zone,
  design.zone_connector
TO navder_studio_design_rw;
GRANT SELECT,INSERT,UPDATE ON
  design.base_map_version,
  design.base_map_version_transform_pipeline,
  design.base_map_version_transform_operation,
  design.base_map_version_transform_resource,
  design.base_map_version_transform_operation_resource,
  design.base_map_version_control_point
TO navder_geospatial_admin_rw;
GRANT SELECT ON
  design.environment_representation,
  design.environment_representation_revision,
  design.environment_representation_revision_source,
  design.base_map_version_spatial_asset,
  design.base_map_version_spatial_asset_processing_run,
  design.base_map_version_spatial_asset_validation,
  design.base_map_version_spatial_asset_runtime_approval,
  design.event_map_version_runtime_publication,
  design.event_map_version_runtime_publication_asset
TO navder_geospatial_admin_rw;
GRANT SELECT,INSERT,UPDATE ON
  design.navigation_level,design.hazard,design.hazard_path,design.crossing,
  design.ramp_path_segment,design.flight_path_segment,design.escalator_path_segment,
  design.elevator_stop,design.elevator_stop_connection
TO navder_studio_design_rw;
-- The Studio authoring role may continue direct DML on path segments and
-- transition-association tables: the unique membership ledger is maintained by
-- database-owned SECURITY DEFINER triggers and cannot be bypassed by ordinary DML.
-- TRUNCATE is excluded because it does not fire row triggers.
REVOKE TRUNCATE ON design.path_segment,design.ramp_path_segment,design.flight_path_segment,design.escalator_path_segment
FROM navder_studio_design_rw;
REVOKE TRUNCATE ON design.path_segment,design.ramp_path_segment,design.flight_path_segment,design.escalator_path_segment
FROM PUBLIC;
REVOKE ALL ON design.path_segment_membership_claim FROM PUBLIC,navder_studio_design_rw;

-- Only the dedicated approval capability may update Event Map Version status.
-- Preserve the Studio role's pre-existing effective UPDATE access to every other
-- column, but remove its ability to update status directly. Fail closed if an
-- inherited grant or ownership path still gives it status UPDATE.
DO $approval_privileges$
DECLARE r record; v_columns text;
BEGIN
  SELECT string_agg(format('%I',a.attname),', ' ORDER BY a.attnum)
    INTO v_columns
    FROM pg_attribute a
   WHERE a.attrelid='design.event_map_version'::regclass
     AND a.attnum>0 AND NOT a.attisdropped AND a.attname<>'status'
     AND has_column_privilege('navder_studio_design_rw','design.event_map_version',a.attnum,'UPDATE');
  REVOKE UPDATE ON design.event_map_version FROM navder_studio_design_rw;
  REVOKE UPDATE(status) ON design.event_map_version FROM navder_studio_design_rw;
  REVOKE UPDATE ON design.event_map_version FROM PUBLIC;
  REVOKE UPDATE(status) ON design.event_map_version FROM PUBLIC;
  IF v_columns IS NOT NULL THEN
    EXECUTE 'GRANT UPDATE ('||v_columns||') ON design.event_map_version TO navder_studio_design_rw';
  END IF;
  IF has_column_privilege('navder_studio_design_rw','design.event_map_version','status','UPDATE') THEN
    RAISE EXCEPTION 'Studio role still has effective UPDATE(status) on event_map_version through ownership or inherited privileges; resolve outside Migration 024';
  END IF;
END;
$approval_privileges$;

-- Fail closed if any other non-DBA application role can update status. The table
-- owner, superusers and the migration executor remain trusted database-admin paths.
DO $status_privilege_check$
DECLARE
  v_owner oid;
  r record;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid='design.event_map_version'::regclass;

  -- Remove any remaining direct status-update grants from application roles,
  -- including grants inherited through group roles. Keep the dedicated approval
  -- capability, the table owner, and DBA/superuser paths intact. This addresses
  -- stale grants that may have survived on roles other than design_rw.
  FOR r IN
    SELECT oid, rolname
      FROM pg_roles
     WHERE rolname <> 'navder_studio_approval_executor'
       AND rolname <> current_user
       AND NOT rolsuper
       AND oid <> v_owner
       AND NOT pg_has_role(oid,v_owner,'MEMBER')
       AND left(rolname,3) <> 'pg_'
  LOOP
    EXECUTE format(
      'REVOKE UPDATE(status) ON design.event_map_version FROM %I',
      r.rolname
    );
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM pg_roles AS role_entry
     WHERE role_entry.rolname <> 'navder_studio_approval_executor'
       AND role_entry.rolname <> current_user
       AND left(role_entry.rolname,3) <> 'pg_'
       AND NOT role_entry.rolsuper
       AND role_entry.oid <> v_owner
       AND NOT pg_has_role(role_entry.oid,v_owner,'MEMBER')
       AND has_column_privilege(role_entry.rolname,'design.event_map_version','status','UPDATE')
  ) THEN
    RAISE EXCEPTION 'A non-DBA application role still has effective UPDATE(status) on event_map_version. Check role memberships and ownership; migration aborted.';
  END IF;
END;
$status_privilege_check$;

-- Studio must not own protected tables or be able to act as their owner. An owner
-- can disable triggers and would bypass the membership ledger.
DO $protected_owners$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
             WHERE n.nspname='design'
               AND c.relname IN ('event_map_version','path_segment','ramp_path_segment','flight_path_segment','escalator_path_segment','path_segment_membership_claim')
               AND pg_has_role('navder_studio_design_rw',c.relowner,'MEMBER')) THEN
    RAISE EXCEPTION 'navder_studio_design_rw is or can SET ROLE to an owner of a protected table; owner privileges can disable enforcement triggers';
  END IF;
  IF has_table_privilege('navder_studio_design_rw','design.path_segment','TRUNCATE')
     OR has_table_privilege('navder_studio_design_rw','design.ramp_path_segment','TRUNCATE')
     OR has_table_privilege('navder_studio_design_rw','design.flight_path_segment','TRUNCATE')
     OR has_table_privilege('navder_studio_design_rw','design.escalator_path_segment','TRUNCATE') THEN
    RAISE EXCEPTION 'navder_studio_design_rw retains effective TRUNCATE on a protected table; resolve inherited privilege before proceeding';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_roles r
     WHERE NOT r.rolsuper AND r.oid<>current_user::regrole::oid
       AND NOT EXISTS (
         SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='design'
            AND c.relname IN ('path_segment','ramp_path_segment','flight_path_segment','escalator_path_segment')
            AND (c.relowner=r.oid OR pg_has_role(r.oid,c.relowner,'MEMBER'))
       )
       AND (has_table_privilege(r.rolname,'design.path_segment','TRUNCATE')
         OR has_table_privilege(r.rolname,'design.ramp_path_segment','TRUNCATE')
         OR has_table_privilege(r.rolname,'design.flight_path_segment','TRUNCATE')
         OR has_table_privilege(r.rolname,'design.escalator_path_segment','TRUNCATE'))
  ) THEN
    RAISE EXCEPTION 'A non-DBA application role retains TRUNCATE on a protected path/transition table; resolve before proceeding';
  END IF;
END;
$protected_owners$;
GRANT SELECT ON
  design.navigation_level,design.hazard,design.hazard_path,design.crossing,
  design.ramp_path_segment,design.flight_path_segment,design.escalator_path_segment,
  design.elevator_stop,design.elevator_stop_connection
TO navder_geospatial_admin_rw;

-- Sequence privileges for identity-backed tables are granted explicitly.
DO $sequence_grants$
DECLARE r record; s regclass;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('base_map_version_transform_pipeline','transform_pipeline_id'),
    ('base_map_version_transform_operation','transform_operation_id'),
    ('base_map_version_transform_resource','transform_resource_id'),
    ('base_map_version_control_point','control_point_id'),
    ('environment_representation','environment_representation_id'),
    ('environment_representation_revision','environment_representation_revision_id'),
    ('environment_representation_revision_source','representation_source_id'),
    ('event_map_version_runtime_publication','runtime_publication_id'),
    ('base_map_version_spatial_asset','spatial_asset_id'),
    ('base_map_version_spatial_asset_processing_run','processing_run_id'),
    ('base_map_version_spatial_asset_validation','validation_report_id'),
    ('base_map_version_spatial_asset_runtime_approval','runtime_approval_id'),
    ('navigation_level','navigation_level_id'),('hazard','hazard_id'),('crossing','crossing_id'),
    ('elevator_stop','elevator_stop_id')
  ) AS x(table_name,column_name) LOOP
    s:=pg_get_serial_sequence('design.'||r.table_name,r.column_name)::regclass;
    IF s IS NOT NULL THEN
      IF r.table_name IN ('base_map_version_transform_pipeline','base_map_version_transform_operation','base_map_version_transform_resource','base_map_version_control_point','environment_representation','environment_representation_revision','environment_representation_revision_source','base_map_version_spatial_asset_runtime_approval','event_map_version_runtime_publication') THEN
        EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO navder_geospatial_admin_rw',s);
      END IF;
      IF r.table_name IN ('base_map_version_spatial_asset','base_map_version_spatial_asset_processing_run',
         'base_map_version_spatial_asset_validation') THEN
        EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO navder_asset_pipeline_rw',s);
      END IF;
      IF r.table_name IN ('environment_representation','environment_representation_revision','environment_representation_revision_source') THEN
        EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO navder_studio_design_rw',s);
      END IF;
      IF r.table_name IN ('navigation_level','hazard','crossing','elevator_stop') THEN
        EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO navder_studio_design_rw',s);
      END IF;
    END IF;
  END LOOP;
END;
$sequence_grants$;
-- Deliberately do not alter default privileges: that would affect unrelated future functions.
-- Base Map Version identity sequence is needed by the geospatial administration role.
GRANT USAGE, SELECT ON SEQUENCE design.base_map_version_base_map_version_id_seq TO navder_geospatial_admin_rw;

-- No PUBLIC EXECUTE on newly introduced application-callable functions.
REVOKE ALL ON FUNCTION design.claim_path_segment_membership(bigint,bigint,text,bigint,bigint) FROM PUBLIC,navder_studio_design_rw;
REVOKE ALL ON FUNCTION design.sync_ordinary_path_segment_membership_claim() FROM PUBLIC,navder_studio_design_rw;
REVOKE ALL ON FUNCTION design.sync_transition_path_segment_membership_claim() FROM PUBLIC,navder_studio_design_rw;
DO $ledger_acl_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_class c
    CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a
    WHERE c.oid='design.path_segment_membership_claim'::regclass
      AND a.grantee<>c.relowner
  ) THEN
    RAISE EXCEPTION 'The path-segment membership ledger has privileges for a non-owner role; remove default/inherited object grants before proceeding';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
    WHERE n.nspname='design'
      AND p.proname IN ('claim_path_segment_membership','sync_ordinary_path_segment_membership_claim','sync_transition_path_segment_membership_claim')
      AND a.grantee<>p.proowner AND a.privilege_type='EXECUTE'
  ) THEN
    RAISE EXCEPTION 'A non-owner role can execute a membership-ledger SECURITY DEFINER function; remove default/inherited function grants before proceeding';
  END IF;
END;
$ledger_acl_check$;
REVOKE ALL ON FUNCTION design.guard_bmv_reference_child_draft_append_only() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_environment_representation_immutable() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_environment_representation_identity() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_environment_representation_revision() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_environment_representation_revision_source() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_event_map_version_runtime_publication() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_runtime_publication_asset() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.ensure_runtime_publication_has_assets() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_event_map_version_runtime_publication() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_bmv_profile_and_freeze() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_spatial_processing_run() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_bmv_spatial_append_only() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_spatial_asset_registration() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_spatial_validation_report() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_runtime_asset_approval() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.set_event_map_geometry_contract() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_enu_component_geometry() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_event_map_enu_approval() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_m024_component_identity() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_crossing_path_endpoints() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_transition_segment_exclusivity() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_transition_navigation_levels() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_enu_navigation_level_membership() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_navigation_level_profile() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_transition_geometry() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.validate_transition_geometry_for_parent(bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION design.validate_transition_geometry_for_parent(bigint,text,bigint) TO navder_studio_design_rw;
REVOKE ALL ON FUNCTION design.guard_hazard_geometry_contract() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_poi_access_level_contract() FROM PUBLIC;

-- navder_studio_control is deliberately unchanged. No role membership is
-- assigned. Existing grants on navder_studio_design_rw are not revoked.

-- ------------------------------ COMMENTS ------------------------------------
COMMENT ON TABLE design.navigation_level IS 'Version-scoped semantic navigable surface/stratum. It is independent of environment representations and is not a constant-Z plane; component geometry stores its actual local ENU XYZ coordinates.';
COMMENT ON TABLE design.environment_representation IS 'Stable identity for one environmental depiction of a Base Map Version. Multiple identities, such as a block model and drone-derived model, may share one Base Map Version when they use its approved geographic reference and exact alignment fingerprint. Replacing a depiction does not require navigation component recreation. This is distinct from the design.asset catalogue used for Blender/Unity POI assets.';
COMMENT ON COLUMN design.environment_representation.representation_kind IS 'Nonblank representation classification label. The controlled environment/asset classification vocabulary is intentionally left for the separate Task 6 vocabulary decision.';
COMMENT ON TABLE design.environment_representation_revision_source IS 'Immutable per-revision source provenance and reproducible source-to-ENU conversion record: source CRS/units, exact transformation and parameters, software/version, dependency manifest, target alignment fingerprint and validation evidence. dependency_manifest is an ordered JSON array of objects with role, name, version, uri and sha256 keys; source_crs_definition is a complete machine-readable CRS definition, not a display label.';
COMMENT ON TABLE design.environment_representation_revision IS 'Immutable, independently versioned environment representation revision. Its alignment fingerprint must match and is locked to the owning Base Map Version.';
COMMENT ON COLUMN design.environment_representation_revision_source.dependency_manifest IS 'Ordered structured list of all transformation/runtime dependencies, including name, version, role, URI and checksum where applicable.';
COMMENT ON COLUMN design.environment_representation_revision_source.validation_evidence IS 'Immutable structured evidence for this source conversion, including PASS/FAIL/INDETERMINATE, validator identity/version, report URI and SHA-256.';
COMMENT ON COLUMN design.environment_representation_revision.revision_metadata IS 'Immutable descriptive and production metadata for this representation revision; spatial assets and processing runs are stored in child tables.';
COMMENT ON COLUMN design.navigation_level.level_order IS 'Positive authoring/display order within this Event Map Version. It is not an elevation value and does not imply vertical ordering.';
COMMENT ON COLUMN design.ramp.endpoint_tolerance_m IS 'Authored 3D landing and consecutive-segment continuity tolerance in metres; must be supplied for NAVDER_ENU_3D_V1.';
COMMENT ON COLUMN design.flight.endpoint_tolerance_m IS 'Authored 3D landing and consecutive-segment continuity tolerance in metres; must be supplied for NAVDER_ENU_3D_V1.';
COMMENT ON COLUMN design.escalator.endpoint_tolerance_m IS 'Authored 3D landing and consecutive-segment continuity tolerance in metres; must be supplied for NAVDER_ENU_3D_V1.';
COMMENT ON TABLE design.event_map_version_runtime_publication IS 'Append-only runtime build/publication record pinning one approved Event Map Version to one exact environment representation revision, runtime target and deployment manifest. It is created after approval and before transition to PUBLISHED; attendee activation/deployment is separate.';
COMMENT ON TABLE design.event_map_version_runtime_publication_asset IS 'Approved runtime asset set included in one runtime publication. Each approval must belong to the publication representation revision and runtime target.';
COMMENT ON TABLE design.base_map_version_spatial_asset IS 'Append-only external spatial asset registrations scoped to one immutable environment representation revision under a Base Map Version. Derivatives may be appended after approval; registered assets are immutable.';
COMMENT ON TABLE design.base_map_version_spatial_asset_processing_run IS 'Append-only terminal processing-attempt records, including failed/indeterminate attempts; insert one immutable row after each attempt completes. An in-progress job state belongs in a separate operational queue, not this history table.';
COMMENT ON TABLE design.base_map_version_spatial_asset_validation IS 'Immutable binary-inspection evidence comparing a specific immediate parent/child pair. A PASS requires exact canonical ENU bounds and alignment fingerprint equality; surface-deviation tolerance is independent and cannot permit spatial placement changes.';
COMMENT ON TABLE design.base_map_version_spatial_asset_runtime_approval IS 'Immutable approval pinning a runtime asset, its PASS validation report, binary checksum and exact environment representation revision.';
COMMENT ON TABLE design.hazard IS 'Versioned local ENU hazard point; insert/update is explicitly restricted to NAVDER_ENU_3D_V1 Event Map Versions; notification distance is measured along associated 3D path geometry.';
COMMENT ON TABLE design.poi_path_connector IS 'Versioned POI access associations. A POI may connect to multiple path connectors on different navigation levels; the POI itself has no single navigation_level_id. Studio API validates physical access to walkable surfaces.';
COMMENT ON TABLE design.crossing IS 'Versioned classification of one existing path segment with explicit authored A/B junctions and direction permissions. Geometry and level references are revalidated at Event Map Version approval.';
COMMENT ON FUNCTION design.validate_transition_geometry_for_parent(bigint,text,bigint) IS 'Validates the complete current geometry and landing state for one ramp, flight or escalator parent. Called by the deferred transition trigger wrapper for both OLD and NEW parents when an association is reassigned.';
COMMENT ON FUNCTION design.guard_enu_navigation_level_membership() IS 'Validates navigation-level membership and rejects an ordinary path-segment level assignment when a transition claim exists. Cross-table concurrency is enforced by the unique path_segment_membership_claim ledger maintained by SECURITY DEFINER row triggers.';
COMMENT ON FUNCTION design.validate_transition_geometry() IS 'Deferred constraint-trigger wrapper. On association reassignment, validates both the old and new transition parents at transaction end so neither can be left incomplete.';
COMMENT ON FUNCTION design.guard_transition_segment_exclusivity() IS 'Validates that a transition association references an ENU path segment on the transition route. Cross-table exclusivity across ordinary membership and ramp/flight/escalator claims is enforced by the unique path_segment_membership_claim ledger.';


COMMENT ON ROLE navder_studio_approval_executor IS 'NOLOGIN capability role. Grants only UPDATE(status) on design.event_map_version (plus schema USAGE). The trusted Studio API login must also inherit navder_studio_design_rw for SELECT and ordinary authoring access; DBA provisions both memberships separately. The approval trigger is SECURITY INVOKER.';

COMMIT;

-- Migration 024 complete. Verify object counts, constraints, triggers, indexes,
-- functions and ACLs against navder_migration_test before using the Studio API.

-- ============================================================================
-- END OF MIGRATION 024.
-- ============================================================================
