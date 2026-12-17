-- Navder Migration 024 Task 5 — Case 47B Session A
-- Flight is first writer. Start Session B during the 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47b_session_a_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47B Session A is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47b_session_a_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.flight IN SHARE ROW EXCLUSIVE MODE;

DO $case47b_session_a$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_flight_id bigint;
  v_flight_identity_id bigint;
  v_staircase_id bigint;
  v_support_segment_id bigint;
  v_contested_segment_id bigint;
  v_from_connector_id bigint;
  v_to_connector_id bigint;
BEGIN
  SELECT staircase_id INTO STRICT v_staircase_id
  FROM design.staircase WHERE name='TASK5_CASE47B_STAIRCASE'
    AND event_map_version_id=v_event_map_version_id;
  SELECT path_segment_id INTO STRICT v_support_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=v_event_map_version_id
    AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
    AND metadata->>'role'='FLIGHT_SUPPORT';
  SELECT path_segment_id INTO STRICT v_contested_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=v_event_map_version_id
    AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
    AND metadata->>'role'='SHARED_CONTESTED';
  SELECT path_connector_id INTO STRICT v_from_connector_id
  FROM design.path_connector WHERE name='TASK5_CASE47B_C0'
    AND event_map_version_id=v_event_map_version_id;
  SELECT path_connector_id INTO STRICT v_to_connector_id
  FROM design.path_connector WHERE name='TASK5_CASE47B_C2'
    AND event_map_version_id=v_event_map_version_id;
  SELECT map_component_identity_id INTO STRICT v_flight_identity_id
  FROM design.map_component_identity
  WHERE event_map_id=v_event_map_id
    AND stable_key='d47b0000-0000-4000-8000-000000000012'::uuid;
  SELECT COALESCE(MAX(flight_id),0)+1 INTO v_flight_id FROM design.flight;

  INSERT INTO design.flight(
    flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,
    map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
    allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
  ) VALUES (
    v_flight_id,v_staircase_id,1,'TASK5_CASE47B_FLIGHT',v_event_map_id,v_event_map_version_id,
    v_flight_identity_id,9900241101,9900241102,true,true,
    v_from_connector_id,v_to_connector_id,0.05
  );

  -- Insert Flight's private support segment first, then the contested segment.
  INSERT INTO design.flight_path_segment(
    event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
  ) VALUES
    (v_event_map_id,v_event_map_version_id,v_flight_id,v_support_segment_id,1),
    (v_event_map_id,v_event_map_version_id,v_flight_id,v_contested_segment_id,2);
END;
$case47b_session_a$;

SELECT 'CASE 47B SESSION A: flight claim is uncommitted; start Session B now' AS instruction;
SELECT pg_sleep(60);
COMMIT;

DO $case47b_session_a_verify$
DECLARE v_contested_segment_id bigint; v_flight_id bigint;
BEGIN
  SELECT path_segment_id INTO STRICT v_contested_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=9900240005
    AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
    AND metadata->>'role'='SHARED_CONTESTED';
  SELECT flight_id INTO STRICT v_flight_id
  FROM design.flight WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47B_FLIGHT';
  IF (SELECT count(*) FROM design.path_segment_membership_claim
      WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id
        AND membership_kind='FLIGHT' AND transition_id=v_flight_id AND navigation_level_id IS NULL) <> 1
     OR (SELECT count(*) FROM design.flight_path_segment
         WHERE event_map_version_id=9900240005 AND flight_id=v_flight_id) <> 2
     OR EXISTS (SELECT 1 FROM design.ramp_path_segment
                WHERE event_map_version_id=9900240005
                  AND path_segment_id IN (
                    SELECT path_segment_id FROM design.path_segment
                    WHERE event_map_version_id=9900240005
                      AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
                  ))
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim c
                JOIN design.path_segment ps
                  ON ps.event_map_version_id=c.event_map_version_id
                 AND ps.path_segment_id=c.path_segment_id
                WHERE ps.event_map_version_id=9900240005
                  AND ps.metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
                  AND c.membership_kind<>'FLIGHT') THEN
    RAISE EXCEPTION 'CASE 47B FAIL: committed flight claim is missing or contested segment has another claim';
  END IF;
  RAISE NOTICE 'CASE 47B SESSION A PASS: flight transition claim committed on the shared contested segment';
END;
$case47b_session_a_verify$;
