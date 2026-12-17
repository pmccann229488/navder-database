-- Navder Migration 024 Task 5 — Case 47F Session A
-- Ramp is first writer. Start Session B during the 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47F_session_a_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47F Session A is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47F_session_a_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.ramp IN SHARE ROW EXCLUSIVE MODE;

DO $case47F_session_a$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_transition_id bigint;
  v_transition_identity_id bigint;
  v_traversal_path_id bigint;
  v_contested_segment_id bigint;
  v_support_segment_id bigint;
  v_from_connector_id bigint;
  v_to_connector_id bigint;
BEGIN
  SELECT traversal_path_id INTO STRICT v_traversal_path_id FROM design.traversal_path WHERE name='TASK5_CASE47F_R1_TRAVERSAL' AND event_map_version_id=v_event_map_version_id;
  SELECT path_segment_id INTO STRICT v_contested_segment_id FROM design.path_segment WHERE event_map_version_id=v_event_map_version_id AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP' AND metadata->>'role'='SHARED_CONTESTED';
  SELECT path_segment_id INTO STRICT v_support_segment_id FROM design.path_segment WHERE event_map_version_id=v_event_map_version_id AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP' AND metadata->>'role'='RAMP_SUPPORT';
  SELECT path_connector_id INTO STRICT v_from_connector_id FROM design.path_connector WHERE name='TASK5_CASE47F_R1_C0' AND event_map_version_id=v_event_map_version_id;
  SELECT path_connector_id INTO STRICT v_to_connector_id FROM design.path_connector WHERE name='TASK5_CASE47F_R1_C2' AND event_map_version_id=v_event_map_version_id;
  SELECT map_component_identity_id INTO STRICT v_transition_identity_id FROM design.map_component_identity WHERE event_map_id=v_event_map_id AND stable_key='f47f1000-0000-4000-8000-000000000010'::uuid;
  SELECT COALESCE(MAX(ramp_id),0)+1 INTO v_transition_id FROM design.ramp;

  INSERT INTO design.ramp(ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id,from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m)
  VALUES (v_transition_id,v_traversal_path_id,'TASK5_CASE47F_R1_RAMP',v_event_map_id,v_event_map_version_id,v_transition_identity_id,9900241101,9900241102,true,true,v_from_connector_id,v_to_connector_id,0.05);

  INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no) VALUES
    (v_event_map_id,v_event_map_version_id,v_transition_id,v_support_segment_id,1),
    (v_event_map_id,v_event_map_version_id,v_transition_id,v_contested_segment_id,2);
END;
$case47F_session_a$;

SELECT 'CASE 47F SESSION A: ramp claim is uncommitted; start Session B now' AS instruction;
SELECT pg_sleep(60);
COMMIT;

DO $case47F_session_a_verify$
DECLARE v_contested_segment_id bigint; v_transition_id bigint;
BEGIN
  SELECT path_segment_id INTO STRICT v_contested_segment_id FROM design.path_segment WHERE event_map_version_id=9900240005 AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP' AND metadata->>'role'='SHARED_CONTESTED';
  SELECT ramp_id INTO STRICT v_transition_id FROM design.ramp WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47F_R1_RAMP';
  IF (SELECT count(*) FROM design.path_segment_membership_claim WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id AND membership_kind='RAMP' AND transition_id=v_transition_id AND navigation_level_id IS NULL) <> 1
     OR (SELECT count(*) FROM design.ramp_path_segment WHERE event_map_version_id=9900240005 AND ramp_id=v_transition_id) <> 2
     OR EXISTS (SELECT 1 FROM design.escalator_path_segment WHERE event_map_version_id=9900240005 AND path_segment_id IN (SELECT path_segment_id FROM design.path_segment WHERE event_map_version_id=9900240005 AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP'))
     OR (SELECT count(*) FROM design.path_segment_membership_claim c WHERE c.event_map_version_id=9900240005 AND c.path_segment_id IN (SELECT path_segment_id FROM design.path_segment WHERE event_map_version_id=9900240005 AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP')) <> 2
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim c WHERE c.event_map_version_id=9900240005 AND c.path_segment_id IN (SELECT path_segment_id FROM design.path_segment WHERE event_map_version_id=9900240005 AND metadata->>'task5_fixture'='CASE47F_R1_ESCALATOR_RAMP') AND c.membership_kind<>'RAMP') THEN
    RAISE EXCEPTION 'CASE 47F FAIL: committed ramp claim is missing or contested segment has another claim';
  END IF;
  RAISE NOTICE 'CASE 47F SESSION A PASS: ramp transition claim committed on the shared contested segment';
END;
$case47F_session_a_verify$;
