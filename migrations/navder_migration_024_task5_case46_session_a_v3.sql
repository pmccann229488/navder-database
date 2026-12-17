-- Navder Migration 024 Task 5 — Case 46, Session A (ordinary claim wins)
-- Target: navder_migration_test ONLY.
-- Run after case46_setup_v3.sql; start Session B during the 60-second pause.
\set ON_ERROR_STOP on

DO $case46_session_a_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 46 Session A is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case46_session_a_database_guard$;

BEGIN ISOLATION LEVEL READ COMMITTED;

UPDATE design.path_segment
   SET navigation_level_id=9900241102
 WHERE event_map_version_id=9900240005
   AND path_segment_id=9900244601;

DO $case46_session_a_row_guard$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM design.path_segment_membership_claim
    WHERE event_map_version_id=9900240005
      AND path_segment_id=9900244601
      AND membership_kind='ORDINARY'
      AND navigation_level_id=9900241102
      AND transition_id IS NULL
  ) THEN
    RAISE EXCEPTION 'CASE 46 FAIL: ordinary membership ledger claim was not created';
  END IF;
END;
$case46_session_a_row_guard$;

SELECT 'CASE 46 SESSION A: ordinary claim is uncommitted; start Session B now' AS instruction;
SELECT pg_sleep(60);
COMMIT;
SELECT 'CASE 46 SESSION A: committed ordinary navigation-level claim' AS result;
