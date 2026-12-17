-- Navder Migration 024 Task 5 — Case 45, Session B (ordinary claim loses)
-- Start this in terminal B during Session A's 60-second pause.
-- The UPDATE should block on the shared ledger key, then raise unique_violation
-- after Session A commits. The DO block catches only that expected conflict.
\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL READ COMMITTED;

DO $case45_session_b$
BEGIN
  BEGIN
    UPDATE design.path_segment
       SET navigation_level_id=9900241101
     WHERE event_map_version_id=9900240005
       AND path_segment_id=9900243601;

    RAISE EXCEPTION 'CASE 45 FAIL: ordinary membership update unexpectedly succeeded'
      USING ERRCODE='P0001';
  EXCEPTION
    WHEN unique_violation THEN
      RAISE NOTICE 'CASE 45 PASS: transition claim committed first; competing ordinary membership failed with unique_violation';
  END;
END;
$case45_session_b$;

ROLLBACK;
