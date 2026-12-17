-- Navder Migration 024 Task 5 — Case 47D Session A
-- Escalator is first writer. Start Session B during the 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47d_session_a_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47D Session A is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47d_session_a_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.escalator IN SHARE ROW EXCLUSIVE MODE;

DO $case47d_session_a$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_escalator_id bigint;
  v_escalator_identity_id bigint;
  v_traversal_path_id bigint;
  v_contested_segment_id bigint;
  v_support_segment_id bigint;
  v_from_connector_id bigint;
  v_to_connector_id bigint;
BEGIN
  SELECT traversal_path_id INTO STRICT v_traversal_path_id
  FROM design.traversal_path WHERE name='TASK5_CASE47D_TRAVERSAL'
    AND event_map_version_id=v_event_map_version_id;
  SELECT path_segment_id INTO STRICT v_contested_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=v_event_map_version_id
    AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
    AND metadata->>'role'='SHARED_CONTESTED';
  SELECT path_segment_id INTO STRICT v_support_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=v_event_map_version_id
    AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
    AND metadata->>'role'='ESCALATOR_SUPPORT';
  SELECT path_connector_id INTO STRICT v_from_connector_id
  FROM design.path_connector WHERE name='TASK5_CASE47D_C1'
    AND event_map_version_id=v_event_map_version_id;
  SELECT path_connector_id INTO STRICT v_to_connector_id
  FROM design.path_connector WHERE name='TASK5_CASE47D_C3'
    AND event_map_version_id=v_event_map_version_id;
  SELECT map_component_identity_id INTO STRICT v_escalator_identity_id
  FROM design.map_component_identity
  WHERE event_map_id=v_event_map_id
    AND stable_key='d47d0000-0000-4000-8000-000000000012'::uuid;
  SELECT COALESCE(MAX(escalator_id),0)+1 INTO v_escalator_id FROM design.escalator;

  INSERT INTO design.escalator(
    escalator_id,traversal_path_id,name,event_map_id,event_map_version_id,
    map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
    allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
  ) VALUES (
    v_escalator_id,v_traversal_path_id,'TASK5_CASE47D_ESCALATOR',v_event_map_id,v_event_map_version_id,
    v_escalator_identity_id,9900241102,9900241101,true,true,
    v_from_connector_id,v_to_connector_id,0.05
  );

  -- Escalator traverses S2 then S3. Insert the contested segment first.
  INSERT INTO design.escalator_path_segment(
    event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no
  ) VALUES
    (v_event_map_id,v_event_map_version_id,v_escalator_id,v_contested_segment_id,1),
    (v_event_map_id,v_event_map_version_id,v_escalator_id,v_support_segment_id,2);
END;
$case47d_session_a$;

SELECT 'CASE 47D SESSION A: escalator claim is uncommitted; start Session B now' AS instruction;
SELECT pg_sleep(60);
COMMIT;

DO $case47d_session_a_verify$
DECLARE v_contested_segment_id bigint; v_escalator_id bigint;
BEGIN
  SELECT path_segment_id INTO STRICT v_contested_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=9900240005
    AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
    AND metadata->>'role'='SHARED_CONTESTED';
  SELECT escalator_id INTO STRICT v_escalator_id
  FROM design.escalator WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47D_ESCALATOR';
  IF (SELECT count(*) FROM design.path_segment_membership_claim
      WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id
        AND membership_kind='ESCALATOR' AND transition_id=v_escalator_id AND navigation_level_id IS NULL) <> 1
     OR (SELECT count(*) FROM design.escalator_path_segment
         WHERE event_map_version_id=9900240005 AND escalator_id=v_escalator_id) <> 2
     OR EXISTS (SELECT 1 FROM design.flight_path_segment
                WHERE event_map_version_id=9900240005
                  AND path_segment_id IN (
                    SELECT path_segment_id FROM design.path_segment
                    WHERE event_map_version_id=9900240005
                      AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
                  ))
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim c
                JOIN design.path_segment ps
                  ON ps.event_map_version_id=c.event_map_version_id
                 AND ps.path_segment_id=c.path_segment_id
                WHERE ps.event_map_version_id=9900240005
                  AND ps.metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
                  AND c.membership_kind<>'ESCALATOR') THEN
    RAISE EXCEPTION 'CASE 47D FAIL: committed escalator claim is missing or contested segment has another claim';
  END IF;
  RAISE NOTICE 'CASE 47D SESSION A PASS: escalator transition claim committed on the shared contested segment';
END;
$case47d_session_a_verify$;
