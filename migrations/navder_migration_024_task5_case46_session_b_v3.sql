-- Navder Migration 024 Task 5 — Case 46, Session B (transition claim loses)
-- Target: navder_migration_test ONLY.
-- Start in terminal B during Session A's 60-second pause.
-- The transition claim must block, then fail with unique_violation after A commits.
\set ON_ERROR_STOP on

DO $case46_session_b_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 46 Session B is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case46_session_b_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;

DO $case46_session_b$
BEGIN
  BEGIN
    INSERT INTO design.ramp(
      ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id,
      from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
      from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
      9900244901,9900243501,'Case 46 concurrent ramp',9900240004,9900240005,9900244602,
      9900241101,9900241102,true,true,9900243401,9900243402,0.05
    );

    INSERT INTO design.ramp_path_segment(
      event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES (9900240004,9900240005,9900244901,9900244601,1);

    RAISE EXCEPTION 'CASE 46 FAIL: transition membership unexpectedly succeeded'
      USING ERRCODE='P0001';
  EXCEPTION
    WHEN unique_violation THEN
      RAISE NOTICE 'CASE 46 PASS: ordinary claim committed first; competing transition membership failed with unique_violation';
  END;
END;
$case46_session_b$;

ROLLBACK;
