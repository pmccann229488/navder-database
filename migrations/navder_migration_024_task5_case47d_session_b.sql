-- Navder Migration 024 Task 5 — Case 47D Session B
-- Flight competes with Session A's uncommitted escalator claim.
-- Start during Session A's 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47d_session_b_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47D Session B is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47d_session_b_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.flight IN SHARE ROW EXCLUSIVE MODE;

DO $case47d_session_b$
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
  v_stage text := 'FLIGHT_PARENT';
  v_error_message text;
BEGIN
  BEGIN
    SELECT staircase_id INTO STRICT v_staircase_id
    FROM design.staircase WHERE name='TASK5_CASE47D_STAIRCASE'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_segment_id INTO STRICT v_support_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
      AND metadata->>'role'='FLIGHT_SUPPORT';
    SELECT path_segment_id INTO STRICT v_contested_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
      AND metadata->>'role'='SHARED_CONTESTED';
    SELECT path_connector_id INTO STRICT v_from_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47D_C0'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_connector_id INTO STRICT v_to_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47D_C2'
      AND event_map_version_id=v_event_map_version_id;
    SELECT map_component_identity_id INTO STRICT v_flight_identity_id
    FROM design.map_component_identity
    WHERE event_map_id=v_event_map_id
      AND stable_key='d47d0000-0000-4000-8000-000000000011'::uuid;
    SELECT COALESCE(MAX(flight_id),0)+1 INTO v_flight_id FROM design.flight;

    INSERT INTO design.flight(
      flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,
      map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
      allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
      v_flight_id,v_staircase_id,1,'TASK5_CASE47D_FLIGHT',v_event_map_id,v_event_map_version_id,
      v_flight_identity_id,9900241101,9900241102,true,true,
      v_from_connector_id,v_to_connector_id,0.05
    );

    -- Insert Flight's private support segment, then attempt the contested segment.
    v_stage := 'FLIGHT_SUPPORT_CLAIM';
    INSERT INTO design.flight_path_segment(
      event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_flight_id,v_support_segment_id,1);

    v_stage := 'CONTESTED_FLIGHT_CLAIM';
    INSERT INTO design.flight_path_segment(
      event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_flight_id,v_contested_segment_id,2);

    RAISE EXCEPTION 'CASE 47D FAIL: competing flight membership unexpectedly succeeded'
      USING ERRCODE='P0001';
  EXCEPTION
    WHEN unique_violation THEN
      IF v_stage <> 'CONTESTED_FLIGHT_CLAIM' THEN
        RAISE;
      END IF;
      GET STACKED DIAGNOSTICS v_error_message = MESSAGE_TEXT;
      IF v_error_message NOT LIKE 'Path segment % in Event Map Version % already has a conflicting ordinary/transition membership claim' THEN
        RAISE EXCEPTION 'CASE 47D FAIL: unique_violation did not originate from the shared membership ledger; message: %', v_error_message;
      END IF;
      RAISE NOTICE 'CASE 47D EXPECTED CONFLICT: flight waited on the shared ledger key; escalator committed first and flight received the ledger unique_violation';
    WHEN SQLSTATE 'P0001' THEN
      RAISE;
  END;
END;
$case47d_session_b$;

ROLLBACK;

DO $case47d_session_b_verify$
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
      WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id) <> 1
     OR NOT EXISTS (SELECT 1 FROM design.path_segment_membership_claim
                    WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id
                      AND membership_kind='ESCALATOR' AND transition_id=v_escalator_id)
     OR EXISTS (SELECT 1 FROM design.flight WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47D_FLIGHT')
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
                  AND c.membership_kind='FLIGHT') THEN
    RAISE EXCEPTION 'CASE 47D FAIL: competing flight transaction left a stale row or altered the winning escalator claim';
  END IF;
  RAISE NOTICE 'CASE 47D PASS: escalator claim committed; competing flight claim failed with unique_violation; no stale flight row or ledger claim remains';
END;
$case47d_session_b_verify$;
