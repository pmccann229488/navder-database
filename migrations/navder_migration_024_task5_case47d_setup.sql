-- Navder Migration 024 Task 5 — Case 47D fixture
-- Escalator-vs-flight concurrency, escalator is the first writer.
-- Target database: navder_migration_test ONLY.
-- This fixture creates a dedicated path with three contiguous 3D ENU segments:
--   S1 + S2 form the flight route; S2 + S3 form the escalator route.
-- The shared contested segment S2 starts with no membership claim.
\set ON_ERROR_STOP on

DO $case47d_database_guard$
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'Case 47D is restricted to navder_migration_test; current database is %', current_database();
  END IF;
END;
$case47d_database_guard$;

BEGIN;

-- Serialize fixture ID allocation and guarantee a new path has its own sequence range.
LOCK TABLE design.map_component_identity, design.path, design.path_connector,
           design.traversal_path, design.path_segment, design.staircase, design.escalator
  IN SHARE ROW EXCLUSIVE MODE;

DO $case47d_setup$
DECLARE
  v_event_map_id bigint := 9900240004;
  v_event_map_version_id bigint := 9900240005;
  v_event_id bigint;
  v_identity_base bigint;
  v_path_id bigint;
  v_connector_base bigint;
  v_traversal_path_id bigint;
  v_segment_base bigint;
  v_staircase_id bigint;
  v_stable_keys uuid[] := ARRAY[
    'd47d0000-0000-4000-8000-000000000001'::uuid,
    'd47d0000-0000-4000-8000-000000000002'::uuid,
    'd47d0000-0000-4000-8000-000000000003'::uuid,
    'd47d0000-0000-4000-8000-000000000004'::uuid,
    'd47d0000-0000-4000-8000-000000000005'::uuid,
    'd47d0000-0000-4000-8000-000000000006'::uuid,
    'd47d0000-0000-4000-8000-000000000007'::uuid,
    'd47d0000-0000-4000-8000-000000000008'::uuid,
    'd47d0000-0000-4000-8000-000000000009'::uuid,
    'd47d0000-0000-4000-8000-000000000010'::uuid,
    'd47d0000-0000-4000-8000-000000000011'::uuid,
    'd47d0000-0000-4000-8000-000000000012'::uuid
  ];
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM design.event_map_version emv
    WHERE emv.event_map_version_id=v_event_map_version_id
      AND emv.event_map_id=v_event_map_id
      AND emv.status='DRAFT'
      AND emv.geometry_contract_version='NAVDER_ENU_3D_V1'
  ) THEN
    RAISE EXCEPTION 'Case 47D prerequisite missing: Event Map Version 9900240005 must be DRAFT NAVDER_ENU_3D_V1';
  END IF;

  SELECT event_id INTO v_event_id
  FROM design.event_map
  WHERE event_map_id=v_event_map_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Case 47D prerequisite missing: Event Map 9900240004';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM design.navigation_level
    WHERE event_map_version_id=v_event_map_version_id
      AND navigation_level_id=9900241101
  ) OR NOT EXISTS (
    SELECT 1 FROM design.navigation_level
    WHERE event_map_version_id=v_event_map_version_id
      AND navigation_level_id=9900241102
  ) THEN
    RAISE EXCEPTION 'Case 47D prerequisites missing: navigation levels 9900241101 and 9900241102';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM design.traversal_destination
    WHERE event_map_version_id=v_event_map_version_id
      AND traversal_destination_id=9900241502
  ) THEN
    RAISE EXCEPTION 'Case 47D prerequisite missing: traversal destination 9900241502';
  END IF;

  IF EXISTS (
    SELECT 1 FROM design.map_component_identity
    WHERE event_map_id=v_event_map_id AND stable_key=ANY(v_stable_keys)
  ) OR EXISTS (
    SELECT 1 FROM design.path
    WHERE event_map_version_id=v_event_map_version_id
      AND name='TASK5_CASE47D_ESCALATOR_FLIGHT_PATH'
  ) OR EXISTS (
    SELECT 1 FROM design.path_segment
    WHERE event_map_version_id=v_event_map_version_id
      AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT'
  ) OR EXISTS (
    SELECT 1 FROM design.path_connector
    WHERE event_map_version_id=v_event_map_version_id
      AND name LIKE 'TASK5_CASE47D_%'
  ) OR EXISTS (
    SELECT 1 FROM design.traversal_path
    WHERE event_map_version_id=v_event_map_version_id
      AND name='TASK5_CASE47D_TRAVERSAL'
  ) OR EXISTS (
    SELECT 1 FROM design.staircase
    WHERE event_map_version_id=v_event_map_version_id
      AND name='TASK5_CASE47D_STAIRCASE'
  ) OR EXISTS (
    SELECT 1 FROM design.escalator
    WHERE event_map_version_id=v_event_map_version_id
      AND name='TASK5_CASE47D_ESCALATOR'
  ) THEN
    RAISE EXCEPTION 'Case 47D fixture marker or stable-key collision; no fixture inserted';
  END IF;

  SELECT COALESCE(MAX(map_component_identity_id),0)+1
    INTO v_identity_base FROM design.map_component_identity;
  SELECT COALESCE(MAX(path_id),0)+1 INTO v_path_id FROM design.path;
  SELECT COALESCE(MAX(path_connector_id),0)+1
    INTO v_connector_base FROM design.path_connector;
  SELECT COALESCE(MAX(traversal_path_id),0)+1
    INTO v_traversal_path_id FROM design.traversal_path;
  SELECT COALESCE(MAX(path_segment_id),0)+1
    INTO v_segment_base FROM design.path_segment;
  SELECT COALESCE(MAX(staircase_id),0)+1
    INTO v_staircase_id FROM design.staircase;

  INSERT INTO design.map_component_identity(
    map_component_identity_id,event_map_id,component_type,stable_key
  ) VALUES
    (v_identity_base+0,v_event_map_id,'PATH',v_stable_keys[1]),
    (v_identity_base+1,v_event_map_id,'PATH_CONNECTOR',v_stable_keys[2]),
    (v_identity_base+2,v_event_map_id,'PATH_CONNECTOR',v_stable_keys[3]),
    (v_identity_base+3,v_event_map_id,'PATH_CONNECTOR',v_stable_keys[4]),
    (v_identity_base+4,v_event_map_id,'PATH_CONNECTOR',v_stable_keys[5]),
    (v_identity_base+5,v_event_map_id,'TRAVERSAL_PATH',v_stable_keys[6]),
    (v_identity_base+6,v_event_map_id,'PATH_SEGMENT',v_stable_keys[7]),
    (v_identity_base+7,v_event_map_id,'PATH_SEGMENT',v_stable_keys[8]),
    (v_identity_base+8,v_event_map_id,'PATH_SEGMENT',v_stable_keys[9]),
    (v_identity_base+9,v_event_map_id,'STAIRCASE',v_stable_keys[10]),
    (v_identity_base+10,v_event_map_id,'FLIGHT',v_stable_keys[11]),
    (v_identity_base+11,v_event_map_id,'ESCALATOR',v_stable_keys[12]);

  INSERT INTO design.path(
    path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
  ) VALUES (
    v_path_id,v_event_id,'TASK5_CASE47D_ESCALATOR_FLIGHT_PATH',
    v_event_map_id,v_event_map_version_id,v_identity_base+0
  );

  INSERT INTO design.path_connector(
    path_connector_id,path_id,name,event_map_id,event_map_version_id,
    map_component_identity_id,geometry,navigation_level_id
  ) VALUES
    (v_connector_base+0,v_path_id,'TASK5_CASE47D_C0',v_event_map_id,v_event_map_version_id,
     v_identity_base+1,ST_GeomFromEWKT('SRID=0;POINT Z(20 20 0)'),9900241101),
    (v_connector_base+1,v_path_id,'TASK5_CASE47D_C1',v_event_map_id,v_event_map_version_id,
     v_identity_base+2,ST_GeomFromEWKT('SRID=0;POINT Z(22 22 4)'),9900241102),
    (v_connector_base+2,v_path_id,'TASK5_CASE47D_C2',v_event_map_id,v_event_map_version_id,
     v_identity_base+3,ST_GeomFromEWKT('SRID=0;POINT Z(24 24 4)'),9900241102),
    (v_connector_base+3,v_path_id,'TASK5_CASE47D_C3',v_event_map_id,v_event_map_version_id,
     v_identity_base+4,ST_GeomFromEWKT('SRID=0;POINT Z(26 26 8)'),9900241101);

  INSERT INTO design.traversal_path(
    traversal_path_id,name,path_connector_id,traversal_destination_id,
    event_map_id,event_map_version_id,map_component_identity_id
  ) VALUES (
    v_traversal_path_id,'TASK5_CASE47D_TRAVERSAL',v_connector_base+0,9900241502,
    v_event_map_id,v_event_map_version_id,v_identity_base+5
  );

  INSERT INTO design.path_segment(
    path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
    event_map_id,event_map_version_id,map_component_identity_id,metadata
  ) VALUES
    (v_segment_base+0,v_path_id,1,'NORMAL',
     ST_GeomFromEWKT('SRID=0;LINESTRING Z(20 20 0,22 22 4)'),NULL,
     v_event_map_id,v_event_map_version_id,v_identity_base+6,
     jsonb_build_object('task5_fixture','CASE47D_ESCALATOR_FLIGHT','role','FLIGHT_SUPPORT')),
    (v_segment_base+1,v_path_id,2,'NORMAL',
     ST_GeomFromEWKT('SRID=0;LINESTRING Z(22 22 4,24 24 4)'),NULL,
     v_event_map_id,v_event_map_version_id,v_identity_base+7,
     jsonb_build_object('task5_fixture','CASE47D_ESCALATOR_FLIGHT','role','SHARED_CONTESTED')),
    (v_segment_base+2,v_path_id,3,'NORMAL',
     ST_GeomFromEWKT('SRID=0;LINESTRING Z(24 24 4,26 26 8)'),NULL,
     v_event_map_id,v_event_map_version_id,v_identity_base+8,
     jsonb_build_object('task5_fixture','CASE47D_ESCALATOR_FLIGHT','role','ESCALATOR_SUPPORT'));

  INSERT INTO design.staircase(
    staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id
  ) VALUES (
    v_staircase_id,v_traversal_path_id,'TASK5_CASE47D_STAIRCASE',
    v_event_map_id,v_event_map_version_id,v_identity_base+9
  );

  IF (SELECT count(*) FROM design.path_segment
      WHERE event_map_version_id=v_event_map_version_id
        AND metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT') <> 3
     OR EXISTS (SELECT 1 FROM design.path_segment_membership_claim c
                JOIN design.path_segment ps
                  ON ps.event_map_version_id=c.event_map_version_id
                 AND ps.path_segment_id=c.path_segment_id
                WHERE ps.event_map_version_id=v_event_map_version_id
                  AND ps.metadata->>'task5_fixture'='CASE47D_ESCALATOR_FLIGHT') THEN
    RAISE EXCEPTION 'Case 47D fixture verification failed: expected three unclaimed segments';
  END IF;

  RAISE NOTICE 'CASE 47D FIXTURE READY: dedicated path %, segments %, %, %; contested segment has no membership claim',
    v_path_id,v_segment_base,v_segment_base+1,v_segment_base+2;
END;
$case47d_setup$;

COMMIT;
