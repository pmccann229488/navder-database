-- Navder Migration 024 Task 5 — clean ONLY the disposable Case 47E and 47F fixtures.
-- Stable component identities are retained and retired, never deleted.
-- This does NOT clear the database, reset sequences, or touch Cases 47A-47D / other data.
-- Target database: navder_migration_test ONLY.
\set ON_ERROR_STOP on

DO $database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Cleanup is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$database_guard$;

BEGIN;

LOCK TABLE design.map_component_identity,
           design.path,
           design.path_connector,
           design.traversal_path,
           design.path_segment,
           design.ramp,
           design.ramp_path_segment,
           design.escalator,
           design.escalator_path_segment
  IN SHARE ROW EXCLUSIVE MODE;

DO $cleanup$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_expected_fixtures text[] := ARRAY[
    'CASE47E_ESCALATOR_RAMP',
    'CASE47F_ESCALATOR_RAMP'
  ];
  v_expected_paths text[] := ARRAY[
    'TASK5_CASE47E_ESCALATOR_RAMP_PATH',
    'TASK5_CASE47F_ESCALATOR_RAMP_PATH'
  ];
  v_expected_traversals text[] := ARRAY[
    'TASK5_CASE47E_TRAVERSAL',
    'TASK5_CASE47F_TRAVERSAL'
  ];
  v_fixture_segment_ids bigint[];
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM design.event_map_version
    WHERE event_map_id = v_event_map_id
      AND event_map_version_id = v_event_map_version_id
      AND status = 'DRAFT'
  ) THEN
    RAISE EXCEPTION 'Expected Event Map Version 9900240005 in DRAFT state; refusing cleanup';
  END IF;

  -- Require both known fixtures, with exactly three segments each, before deleting anything.
  IF (SELECT count(*) FROM design.path
      WHERE event_map_version_id = v_event_map_version_id
        AND name = ANY(v_expected_paths)) <> 2 THEN
    RAISE EXCEPTION 'Expected exactly the two Case 47E/47F fixture paths; refusing cleanup';
  END IF;

  IF (SELECT count(*) FROM design.path_segment
      WHERE event_map_version_id = v_event_map_version_id
        AND metadata->>'task5_fixture' = ANY(v_expected_fixtures)) <> 6 THEN
    RAISE EXCEPTION 'Expected exactly six Case 47E/47F fixture segments; refusing cleanup';
  END IF;

  SELECT array_agg(path_segment_id ORDER BY path_segment_id)
    INTO v_fixture_segment_ids
  FROM design.path_segment
  WHERE event_map_version_id = v_event_map_version_id
    AND metadata->>'task5_fixture' = ANY(v_expected_fixtures);

  IF (SELECT count(*) FROM design.traversal_path
      WHERE event_map_version_id = v_event_map_version_id
        AND name = ANY(v_expected_traversals)) <> 2 THEN
    RAISE EXCEPTION 'Expected exactly the two Case 47E/47F traversal paths; refusing cleanup';
  END IF;

  -- Remove association rows first, then the two possible transition parents.
  DELETE FROM design.ramp_path_segment rps
  USING design.ramp r
  WHERE rps.event_map_version_id = v_event_map_version_id
    AND rps.event_map_version_id = r.event_map_version_id
    AND rps.ramp_id = r.ramp_id
    AND r.name IN ('TASK5_CASE47E_RAMP', 'TASK5_CASE47F_RAMP');

  DELETE FROM design.escalator_path_segment eps
  USING design.escalator e
  WHERE eps.event_map_version_id = v_event_map_version_id
    AND eps.event_map_version_id = e.event_map_version_id
    AND eps.escalator_id = e.escalator_id
    AND e.name IN ('TASK5_CASE47E_ESCALATOR', 'TASK5_CASE47F_ESCALATOR');

  DELETE FROM design.ramp
  WHERE event_map_version_id = v_event_map_version_id
    AND name IN ('TASK5_CASE47E_RAMP', 'TASK5_CASE47F_RAMP');

  DELETE FROM design.escalator
  WHERE event_map_version_id = v_event_map_version_id
    AND name IN ('TASK5_CASE47E_ESCALATOR', 'TASK5_CASE47F_ESCALATOR');

  -- Deleting the fixture segments cascades only their database-owned ledger claims.
  DELETE FROM design.path_segment
  WHERE event_map_version_id = v_event_map_version_id
    AND metadata->>'task5_fixture' = ANY(v_expected_fixtures);

  DELETE FROM design.traversal_path
  WHERE event_map_version_id = v_event_map_version_id
    AND name = ANY(v_expected_traversals);

  DELETE FROM design.path_connector
  WHERE event_map_version_id = v_event_map_version_id
    AND path_id IN (
      SELECT path_id FROM design.path
      WHERE event_map_version_id = v_event_map_version_id
        AND name = ANY(v_expected_paths)
    )
    AND (name LIKE 'TASK5_CASE47E_%' OR name LIKE 'TASK5_CASE47F_%');

  DELETE FROM design.path
  WHERE event_map_version_id = v_event_map_version_id
    AND name = ANY(v_expected_paths);

  -- Stable identities are immutable historical records: retire the 22 fixture
  -- identities rather than deleting them. Require the exact expected set first.
  IF (SELECT count(*) FROM design.map_component_identity
      WHERE event_map_id = v_event_map_id
        AND stable_key IN (
      'd47e0000-0000-4000-8000-000000000001'::uuid,
      'd47e0000-0000-4000-8000-000000000002'::uuid,
      'd47e0000-0000-4000-8000-000000000003'::uuid,
      'd47e0000-0000-4000-8000-000000000004'::uuid,
      'd47e0000-0000-4000-8000-000000000005'::uuid,
      'd47e0000-0000-4000-8000-000000000006'::uuid,
      'd47e0000-0000-4000-8000-000000000007'::uuid,
      'd47e0000-0000-4000-8000-000000000008'::uuid,
      'd47e0000-0000-4000-8000-000000000009'::uuid,
      'd47e0000-0000-4000-8000-000000000010'::uuid,
      'd47e0000-0000-4000-8000-000000000011'::uuid,
      'd47f0000-0000-4000-8000-000000000001'::uuid,
      'd47f0000-0000-4000-8000-000000000002'::uuid,
      'd47f0000-0000-4000-8000-000000000003'::uuid,
      'd47f0000-0000-4000-8000-000000000004'::uuid,
      'd47f0000-0000-4000-8000-000000000005'::uuid,
      'd47f0000-0000-4000-8000-000000000006'::uuid,
      'd47f0000-0000-4000-8000-000000000007'::uuid,
      'd47f0000-0000-4000-8000-000000000008'::uuid,
      'd47f0000-0000-4000-8000-000000000009'::uuid,
      'd47f0000-0000-4000-8000-000000000010'::uuid,
      'd47f0000-0000-4000-8000-000000000011'::uuid
        )) <> 22 THEN
    RAISE EXCEPTION 'Expected exactly 22 stable identities for Case 47E/47F; refusing cleanup';
  END IF;

  UPDATE design.map_component_identity
  SET retired_at = GREATEST(clock_timestamp(), created_at)
  WHERE event_map_id = v_event_map_id
    AND stable_key IN (
      'd47e0000-0000-4000-8000-000000000001'::uuid,
      'd47e0000-0000-4000-8000-000000000002'::uuid,
      'd47e0000-0000-4000-8000-000000000003'::uuid,
      'd47e0000-0000-4000-8000-000000000004'::uuid,
      'd47e0000-0000-4000-8000-000000000005'::uuid,
      'd47e0000-0000-4000-8000-000000000006'::uuid,
      'd47e0000-0000-4000-8000-000000000007'::uuid,
      'd47e0000-0000-4000-8000-000000000008'::uuid,
      'd47e0000-0000-4000-8000-000000000009'::uuid,
      'd47e0000-0000-4000-8000-000000000010'::uuid,
      'd47e0000-0000-4000-8000-000000000011'::uuid,
      'd47f0000-0000-4000-8000-000000000001'::uuid,
      'd47f0000-0000-4000-8000-000000000002'::uuid,
      'd47f0000-0000-4000-8000-000000000003'::uuid,
      'd47f0000-0000-4000-8000-000000000004'::uuid,
      'd47f0000-0000-4000-8000-000000000005'::uuid,
      'd47f0000-0000-4000-8000-000000000006'::uuid,
      'd47f0000-0000-4000-8000-000000000007'::uuid,
      'd47f0000-0000-4000-8000-000000000008'::uuid,
      'd47f0000-0000-4000-8000-000000000009'::uuid,
      'd47f0000-0000-4000-8000-000000000010'::uuid,
      'd47f0000-0000-4000-8000-000000000011'::uuid
    )
    AND retired_at IS NULL;

  -- Fail and roll back if any named fixture artefact remains, or if the
  -- immutable identity records were not retained in retired state.
  IF EXISTS (SELECT 1 FROM design.path WHERE event_map_version_id=v_event_map_version_id AND name=ANY(v_expected_paths))
     OR EXISTS (SELECT 1 FROM design.path_segment WHERE event_map_version_id=v_event_map_version_id AND metadata->>'task5_fixture'=ANY(v_expected_fixtures))
     OR EXISTS (SELECT 1 FROM design.path_connector WHERE event_map_version_id=v_event_map_version_id AND (name LIKE 'TASK5_CASE47E_%' OR name LIKE 'TASK5_CASE47F_%'))
     OR EXISTS (SELECT 1 FROM design.traversal_path WHERE event_map_version_id=v_event_map_version_id AND name=ANY(v_expected_traversals))
     OR EXISTS (SELECT 1 FROM design.ramp WHERE event_map_version_id=v_event_map_version_id AND name IN ('TASK5_CASE47E_RAMP','TASK5_CASE47F_RAMP'))
     OR EXISTS (SELECT 1 FROM design.escalator WHERE event_map_version_id=v_event_map_version_id AND name IN ('TASK5_CASE47E_ESCALATOR','TASK5_CASE47F_ESCALATOR'))
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim WHERE event_map_version_id=v_event_map_version_id AND path_segment_id = ANY(v_fixture_segment_ids))
     OR (SELECT count(*) FROM design.map_component_identity
         WHERE event_map_id=v_event_map_id
           AND (stable_key::text LIKE 'd47e0000-%' OR stable_key::text LIKE 'd47f0000-%')
           AND retired_at IS NOT NULL) <> 22 THEN
    RAISE EXCEPTION 'Case 47E/47F cleanup verification failed; transaction will roll back';
  END IF;

  RAISE NOTICE 'CASE 47E/47F CLEANUP PASS: removed the two disposable fixtures and dependent rows; retained and retired all 22 stable identities; other test cases and database objects were not targeted';
END;
$cleanup$;

COMMIT;
