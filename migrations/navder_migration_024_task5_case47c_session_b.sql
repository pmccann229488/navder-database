-- Navder Migration 024 Task 5 — Case 47C Session B
-- Escalator competes with Session A's uncommitted flight claim.
-- Start during Session A's 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47c_session_b_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47C Session B is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47c_session_b_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.escalator IN SHARE ROW EXCLUSIVE MODE;

DO $case47c_session_b$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_escalator_id bigint;
  v_escalator_identity_id bigint;
  v_traversal_path_id bigint;
  v_contested_segment_id bigint;
  v_support_segment_id bigint;
  v_stage text := 'ESCALATOR_PARENT';
  v_error_message text;
  v_from_connector_id bigint;
  v_to_connector_id bigint;
BEGIN
  BEGIN
    SELECT traversal_path_id INTO STRICT v_traversal_path_id
    FROM design.traversal_path WHERE name='TASK5_CASE47C_TRAVERSAL'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_segment_id INTO STRICT v_contested_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47C_FLIGHT_ESCALATOR'
      AND metadata->>'role'='SHARED_CONTESTED';
    SELECT path_segment_id INTO STRICT v_support_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47C_FLIGHT_ESCALATOR'
      AND metadata->>'role'='ESCALATOR_SUPPORT';
    SELECT path_connector_id INTO STRICT v_from_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47C_C1'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_connector_id INTO STRICT v_to_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47C_C3'
      AND event_map_version_id=v_event_map_version_id;
    SELECT map_component_identity_id INTO STRICT v_escalator_identity_id
    FROM design.map_component_identity
    WHERE event_map_id=v_event_map_id
      AND stable_key='d47c0000-0000-4000-8000-000000000012'::uuid;
    SELECT COALESCE(MAX(escalator_id),0)+1 INTO v_escalator_id FROM design.escalator;

    INSERT INTO design.escalator(
      escalator_id,traversal_path_id,name,event_map_id,event_map_version_id,
      map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
      allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
      v_escalator_id,v_traversal_path_id,'TASK5_CASE47C_ESCALATOR',v_event_map_id,v_event_map_version_id,
      v_escalator_identity_id,9900241102,9900241101,true,true,
      v_from_connector_id,v_to_connector_id,0.05
    );

    -- Attempt the shared contested segment first; it must conflict with Flight.
    v_stage := 'CONTESTED_ESCALATOR_CLAIM';
    INSERT INTO design.escalator_path_segment(
      event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_escalator_id,v_contested_segment_id,1);

    v_stage := 'ESCALATOR_SUPPORT_CLAIM';
    INSERT INTO design.escalator_path_segment(
      event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_escalator_id,v_support_segment_id,2);

    RAISE EXCEPTION 'CASE 47C FAIL: competing escalator membership unexpectedly succeeded'
      USING ERRCODE='P0001';
  EXCEPTION
    WHEN unique_violation THEN
      IF v_stage <> 'CONTESTED_ESCALATOR_CLAIM' THEN
        RAISE;
      END IF;
      GET STACKED DIAGNOSTICS v_error_message = MESSAGE_TEXT;
      IF v_error_message NOT LIKE 'Path segment % in Event Map Version % already has a conflicting ordinary/transition membership claim' THEN
        RAISE EXCEPTION 'CASE 47C FAIL: unique_violation did not originate from the shared membership ledger; message: %', v_error_message;
      END IF;
      RAISE NOTICE 'CASE 47C EXPECTED CONFLICT: escalator waited on the shared ledger key; flight committed first and escalator received the ledger unique_violation';
    WHEN SQLSTATE 'P0001' THEN
      RAISE;
  END;
END;
$case47c_session_b$;

ROLLBACK;

DO $case47c_session_b_verify$
DECLARE v_contested_segment_id bigint; v_flight_id bigint;
BEGIN
  SELECT path_segment_id INTO STRICT v_contested_segment_id
  FROM design.path_segment
  WHERE event_map_version_id=9900240005
    AND metadata->>'task5_fixture'='CASE47C_FLIGHT_ESCALATOR'
    AND metadata->>'role'='SHARED_CONTESTED';
  SELECT flight_id INTO STRICT v_flight_id
  FROM design.flight WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47C_FLIGHT';
  IF (SELECT count(*) FROM design.path_segment_membership_claim
      WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id) <> 1
     OR NOT EXISTS (SELECT 1 FROM design.path_segment_membership_claim
                    WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id
                      AND membership_kind='FLIGHT' AND transition_id=v_flight_id)
     OR EXISTS (SELECT 1 FROM design.escalator WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47C_ESCALATOR')
     OR EXISTS (SELECT 1 FROM design.escalator_path_segment
                WHERE event_map_version_id=9900240005
                  AND path_segment_id IN (
                    SELECT path_segment_id FROM design.path_segment
                    WHERE event_map_version_id=9900240005
                      AND metadata->>'task5_fixture'='CASE47C_FLIGHT_ESCALATOR'
                  ))
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim c
                JOIN design.path_segment ps
                  ON ps.event_map_version_id=c.event_map_version_id
                 AND ps.path_segment_id=c.path_segment_id
                WHERE ps.event_map_version_id=9900240005
                  AND ps.metadata->>'task5_fixture'='CASE47C_FLIGHT_ESCALATOR'
                  AND c.membership_kind='ESCALATOR') THEN
    RAISE EXCEPTION 'CASE 47C FAIL: competing escalator transaction left a stale row or altered the winning flight claim';
  END IF;
  RAISE NOTICE 'CASE 47C PASS: flight claim committed; competing escalator claim failed with unique_violation; no stale escalator row or ledger claim remains';
END;
$case47c_session_b_verify$;
