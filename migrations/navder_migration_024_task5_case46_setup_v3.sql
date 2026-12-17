-- Navder Migration 024 Task 5 — Case 46 committed concurrency fixture (v3)
-- Target: navder_migration_test ONLY.
-- Uses verified free component IDs 9900244601/4602 and ramp ID 9900244901.
-- Uses path 9900243301 sequence_no 3; sequences 1 and 2 are already occupied.
-- Run once after Case 45 has completed successfully.
\set ON_ERROR_STOP on

BEGIN;

DO $case46_setup$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 46 is restricted to navder_migration_test; current database is %', current_database();
  END IF;

  IF NOT EXISTS (SELECT 1 FROM design.path WHERE path_id=9900243301 AND event_map_version_id=9900240005)
     OR NOT EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id=9900243501 AND event_map_version_id=9900240005)
     OR NOT EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id=9900243401 AND event_map_version_id=9900240005)
     OR NOT EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id=9900243402 AND event_map_version_id=9900240005)
     OR NOT EXISTS (SELECT 1 FROM design.navigation_level WHERE navigation_level_id=9900241102 AND event_map_version_id=9900240005) THEN
    RAISE EXCEPTION 'Case 46 prerequisite Case 45 fixture is missing or inconsistent';
  END IF;

  -- Check every relevant identity, row ID, ledger key and path sequence before writing.
  IF EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id IN (9900244601,9900244602))
     OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id=9900244601)
     OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_id=9900243301 AND sequence_no=3)
     OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id=9900244901)
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim WHERE event_map_version_id=9900240005 AND path_segment_id=9900244601) THEN
    RAISE EXCEPTION 'Case 46 v3 fixture collision (component ID, row ID, path sequence, ramp ID or ledger key); no Case 46 fixture inserted';
  END IF;

  INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
  VALUES
    (9900244601,9900240004,'PATH_SEGMENT'),
    (9900244602,9900240004,'RAMP');

  INSERT INTO design.path_segment(
    path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
    event_map_id,event_map_version_id,map_component_identity_id
  ) VALUES (
    9900244601,9900243301,3,'NORMAL',
    ST_GeomFromEWKT('SRID=0;LINESTRING Z(22 22 4,24 24 4)'),NULL,
    9900240004,9900240005,9900244601
  );

  RAISE NOTICE 'CASE 46 FIXTURE READY: path segment 9900244601 at path sequence 3 has no ordinary or transition membership claim';
END;
$case46_setup$;

COMMIT;
