-- Navder Routing Path + Accessibility Assessment — v0.9 behavioural test
-- Purpose: prove routing_path_id is immutable even for an unreferenced DRAFT row.
--
-- Prerequisites:
--   1. Run only against an explicitly approved disposable/test database after
--      the v0.9 draft has been reviewed and installed there.
--   2. Supply -v routing_path_id=<id> for a DRAFT Routing Path that has no
--      routing_path_path, routing_path_brand_asset or accessibility assessment
--      rows. The route must belong to an Event Map Version whose status is DRAFT.
--
-- Example:
--   psql -X -v ON_ERROR_STOP=1 -v routing_path_id=123 -d navder_migration_test \
--     -f navder_routing_accessibility_dba_tests_v0_9.sql
--
-- This test does not create or modify fixture data. The attempted UPDATE must
-- fail with SQLSTATE 23514; the transaction is rolled back at the end.

\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('navder.test_routing_path_id', :'routing_path_id', true);

DO $test$
DECLARE
  v_routing_path_id bigint;
  v_event_map_version_id bigint;
  v_status text;
  v_new_id bigint;
BEGIN
  v_routing_path_id := current_setting('navder.test_routing_path_id')::bigint;

  SELECT rp.event_map_version_id, emv.status
    INTO v_event_map_version_id, v_status
  FROM design.routing_path rp
  JOIN design.event_map_version emv
    ON emv.event_map_id = rp.event_map_id
   AND emv.event_map_version_id = rp.event_map_version_id
  WHERE rp.routing_path_id = v_routing_path_id
  FOR UPDATE OF rp;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Test fixture Routing Path % does not exist', v_routing_path_id;
  END IF;
  IF v_status <> 'DRAFT' THEN
    RAISE EXCEPTION 'Test fixture must belong to a DRAFT Event Map Version; found %', v_status;
  END IF;

  IF EXISTS (SELECT 1 FROM design.routing_path_path WHERE routing_path_id = v_routing_path_id)
     OR EXISTS (SELECT 1 FROM design.routing_path_brand_asset WHERE routing_path_id = v_routing_path_id)
     OR EXISTS (SELECT 1 FROM design.routing_path_accessibility_assessment WHERE routing_path_id = v_routing_path_id) THEN
    RAISE EXCEPTION 'Test fixture must have no dependent membership, brand asset or assessment rows';
  END IF;

  -- Choose a collision-safe negative bigint. The guard must reject before
  -- uniqueness or referential-integrity behaviour can become relevant.
  v_new_id := -1;
  WHILE EXISTS (
    SELECT 1 FROM design.routing_path WHERE routing_path_id = v_new_id
  ) LOOP
    IF v_new_id = -9223372036854775808 THEN
      RAISE EXCEPTION 'Unable to find an unused bigint test ID';
    END IF;
    v_new_id := v_new_id - 1;
  END LOOP;

  BEGIN
    UPDATE design.routing_path
       SET routing_path_id = v_new_id
     WHERE routing_path_id = v_routing_path_id;

    RAISE EXCEPTION 'FAIL: Routing Path primary-key UPDATE unexpectedly succeeded'
      USING ERRCODE = 'P0001';
  EXCEPTION
    WHEN check_violation THEN
      RAISE NOTICE 'PASS: routing_path_id UPDATE rejected with check_violation';
  END;

  IF NOT EXISTS (
    SELECT 1 FROM design.routing_path
    WHERE routing_path_id = v_routing_path_id
      AND event_map_version_id = v_event_map_version_id
  ) THEN
    RAISE EXCEPTION 'FAIL: original Routing Path primary key was not preserved';
  END IF;
END;
$test$;

ROLLBACK;
