-- Navder Migration 024 Task 5 — Case 47B Session B
-- Ramp competes with Session A's uncommitted flight claim.
-- Start during Session A's 60-second pause.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $case47b_session_b_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47B Session B is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47b_session_b_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;
LOCK TABLE design.ramp IN SHARE ROW EXCLUSIVE MODE;

DO $case47b_session_b$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_ramp_id bigint;
  v_ramp_identity_id bigint;
  v_traversal_path_id bigint;
  v_contested_segment_id bigint;
  v_support_segment_id bigint;
  v_stage text := 'RAMP_PARENT';
  v_error_message text;
  v_from_connector_id bigint;
  v_to_connector_id bigint;
BEGIN
  BEGIN
    SELECT traversal_path_id INTO STRICT v_traversal_path_id
    FROM design.traversal_path WHERE name='TASK5_CASE47B_TRAVERSAL'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_segment_id INTO STRICT v_contested_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
      AND metadata->>'role'='SHARED_CONTESTED';
    SELECT path_segment_id INTO STRICT v_support_segment_id
    FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47B_RAMP_FLIGHT'
      AND metadata->>'role'='RAMP_SUPPORT';
    SELECT path_connector_id INTO STRICT v_from_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47B_C1'
      AND event_map_version_id=v_event_map_version_id;
    SELECT path_connector_id INTO STRICT v_to_connector_id
    FROM design.path_connector WHERE name='TASK5_CASE47B_C3'
      AND event_map_version_id=v_event_map_version_id;
    SELECT map_component_identity_id INTO STRICT v_ramp_identity_id
    FROM design.map_component_identity
    WHERE event_map_id=v_event_map_id
      AND stable_key='d47b0000-0000-4000-8000-000000000011'::uuid;
    SELECT COALESCE(MAX(ramp_id),0)+1 INTO v_ramp_id FROM design.ramp;

    INSERT INTO design.ramp(
      ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id,
      from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
      from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
      v_ramp_id,v_traversal_path_id,'TASK5_CASE47B_RAMP',v_event_map_id,v_event_map_version_id,
      v_ramp_identity_id,9900241102,9900241101,true,true,
      v_from_connector_id,v_to_connector_id,0.05
    );

    -- Attempt the shared contested segment first; it must conflict with Flight.
    v_stage := 'CONTESTED_RAMP_CLAIM';
    INSERT INTO design.ramp_path_segment(
      event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_ramp_id,v_contested_segment_id,1);

    v_stage := 'RAMP_SUPPORT_CLAIM';
    INSERT INTO design.ramp_path_segment(
      event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_event_map_version_id,v_ramp_id,v_support_segment_id,2);

    RAISE EXCEPTION 'CASE 47B FAIL: competing ramp membership unexpectedly succeeded'
      USING ERRCODE='P0001';
  EXCEPTION
    WHEN unique_violation THEN
      IF v_stage <> 'CONTESTED_RAMP_CLAIM' THEN
        RAISE;
      END IF;
      GET STACKED DIAGNOSTICS v_error_message = MESSAGE_TEXT;
      IF v_error_message NOT LIKE 'Path segment % in Event Map Version % already has a conflicting ordinary/transition membership claim' THEN
        RAISE EXCEPTION 'CASE 47B FAIL: unique_violation did not originate from the shared membership ledger; message: %', v_error_message;
      END IF;
      RAISE NOTICE 'CASE 47B EXPECTED CONFLICT: ramp waited on the shared ledger key; flight committed first and ramp received the ledger unique_violation';
    WHEN SQLSTATE 'P0001' THEN
      RAISE;
  END;
END;
$case47b_session_b$;

ROLLBACK;

DO $case47b_session_b_verify$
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
      WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id) <> 1
     OR NOT EXISTS (SELECT 1 FROM design.path_segment_membership_claim
                    WHERE event_map_version_id=9900240005 AND path_segment_id=v_contested_segment_id
                      AND membership_kind='FLIGHT' AND transition_id=v_flight_id)
     OR EXISTS (SELECT 1 FROM design.ramp WHERE event_map_version_id=9900240005 AND name='TASK5_CASE47B_RAMP')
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
                  AND c.membership_kind='RAMP') THEN
    RAISE EXCEPTION 'CASE 47B FAIL: competing ramp transaction left a stale row or altered the winning flight claim';
  END IF;
  RAISE NOTICE 'CASE 47B PASS: flight claim committed; competing ramp claim failed with unique_violation; no stale ramp row or ledger claim remains';
END;
$case47b_session_b_verify$;
