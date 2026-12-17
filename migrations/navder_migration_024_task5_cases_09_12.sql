-- Navder Studio — Migration 024 Task 5
-- Focused behavioural tests: cases 1–12
-- Target: navder_migration_test (PostgreSQL 18.6)
--
-- IMPORTANT:
--   * This script is a test harness, not a migration.
--   * It creates a synthetic, explicitly test-only Base Map fixture and then
--     exercises navigation-level and elevator stop/connector requirements in the 69-case specification.
--   * All test data is rolled back on successful completion.
--   * Do not run against production or any database other than navder_migration_test.
--   * Case 8 in the current specification is internally inconsistent with the
--     post-Migration 023 baseline: new unversioned component INSERTs are already
--     prohibited. The script verifies that rejection and records that the
--     legacy-row UPDATE half cannot be exercised on the currently empty database.
--   * Cases 9–12 use a minimal synthetic POI/traversal path because an elevator
--     references a traversal path in the existing schema.

\set ON_ERROR_STOP on

BEGIN;

DO $task5_cases_01_08$
DECLARE
    v_event_id bigint := 9900240001;
    v_base_map_id bigint := 9900240002;
    v_base_map_version_id bigint := 9900240003;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_now timestamptz := clock_timestamp();
    v_payload bytea := convert_to('NAVDER_TASK5_CASES_01_08_SYNTHETIC_FIXTURE_ONLY', 'UTF8');
    v_hash text;
    v_count integer;
BEGIN
    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION 'Task 5 test harness is restricted to navder_migration_test; current database is %', current_database();
    END IF;

    -- Guard against accidental collision with existing records.
    IF EXISTS (SELECT 1 FROM design.event WHERE event_id=v_event_id)
       OR EXISTS (SELECT 1 FROM design.base_map WHERE base_map_id=v_base_map_id)
       OR EXISTS (SELECT 1 FROM design.base_map_version WHERE base_map_version_id=v_base_map_version_id)
       OR EXISTS (SELECT 1 FROM design.event_map WHERE event_map_id=v_event_map_id)
       OR EXISTS (SELECT 1 FROM design.event_map_version WHERE event_map_version_id IN (v_emv_1,v_emv_2)) THEN
        RAISE EXCEPTION 'Task 5 fixture ID collision; no test data has been inserted';
    END IF;

    -- Parent records. The synthetic origin and CRS metadata are test scaffolding,
    -- not a survey claim, vertical datum, or Navder local datum.
    INSERT INTO design.event(event_id,name,start_at,end_at,status)
    VALUES (v_event_id,'TASK5 TEST FIXTURE',v_now,v_now + interval '1 day','DRAFT');

    INSERT INTO design.base_map(base_map_id,name,status)
    VALUES (v_base_map_id,'TASK5 SYNTHETIC BASE MAP','ACTIVE');

    INSERT INTO design.base_map_version(
        base_map_version_id,base_map_id,version_number,name,status,
        horizontal_srid,vertical_datum,vertical_unit,
        geospatial_profile_version,absolute_vertical_reference_status,
        source_horizontal_crs,source_vertical_crs,source_height_convention,
        source_horizontal_unit,source_vertical_unit,
        local_frame_definition,horizontal_accuracy_status,
        vertical_accuracy_status,survey_control_summary,survey_provenance,
        local_frame_origin
    ) VALUES (
        v_base_map_version_id,v_base_map_id,1,'TASK5 SYNTHETIC FIXTURE','DRAFT',
        4326,NULL,'metre',
        'NAVDER_GEOSPATIAL_V2','UNKNOWN',
        '{"authority":"NAVDER_TEST","code":"SYNTHETIC_ENU"}'::jsonb,
        '{"status":"UNKNOWN","fixture_only":true}'::jsonb,
        'UNKNOWN_TEST_FIXTURE','metre','metre',
        '{"axes":["east","north","up"],"axis_order":"X East, Y North, Z Up","units":"metre","fixture_only":true}'::jsonb,
        'UNKNOWN','UNKNOWN',
        '{"fixture_only":true,"control":"synthetic; no survey evidence"}'::jsonb,
        '{"fixture_only":true,"source":"Task 5 behavioural test harness"}'::jsonb,
        ST_SetSRID(ST_MakePoint(0,0),4326)
    );

    -- The Base Map Version approval guard requires four directional pipeline
    -- records and at least one operation per pipeline. The source/ENU pair is
    -- represented by a synthetic identity operation; the WGS84 3D pair is
    -- explicitly UNAVAILABLE because this fixture deliberately supplies no
    -- provenance-backed ellipsoidal origin height.
    INSERT INTO design.base_map_version_transform_pipeline(
        transform_pipeline_id,base_map_version_id,pipeline_type,
        source_crs_definition,target_crs_definition,provenance,
        pipeline_status,unavailable_reason,approved_at
    ) VALUES
      (9900240101,v_base_map_version_id,'SOURCE_TO_ENU',
       '{"authority":"NAVDER_TEST","code":"SYNTHETIC_ENU"}'::jsonb,
       '{"authority":"NAVDER_TEST","code":"ENU_METRES"}'::jsonb,
       '{"fixture_only":true}'::jsonb,'READY',NULL,v_now),
      (9900240102,v_base_map_version_id,'ENU_TO_SOURCE',
       '{"authority":"NAVDER_TEST","code":"ENU_METRES"}'::jsonb,
       '{"authority":"NAVDER_TEST","code":"SYNTHETIC_ENU"}'::jsonb,
       '{"fixture_only":true}'::jsonb,'READY',NULL,v_now),
      (9900240103,v_base_map_version_id,'ENU_TO_WGS84_3D',
       '{"authority":"NAVDER_TEST","code":"ENU_METRES"}'::jsonb,
       '{"authority":"EPSG","code":"4979","axis_order":["latitude","longitude","ellipsoidal_height"]}'::jsonb,
       '{"fixture_only":true,"unavailable_reason":"No ellipsoidal origin height in this synthetic fixture"}'::jsonb,
       'UNAVAILABLE','No provenance-backed ellipsoidal origin height in synthetic test fixture',v_now),
      (9900240104,v_base_map_version_id,'WGS84_3D_TO_ENU',
       '{"authority":"EPSG","code":"4979","axis_order":["latitude","longitude","ellipsoidal_height"]}'::jsonb,
       '{"authority":"NAVDER_TEST","code":"ENU_METRES"}'::jsonb,
       '{"fixture_only":true,"unavailable_reason":"No ellipsoidal origin height in this synthetic fixture"}'::jsonb,
       'UNAVAILABLE','No provenance-backed ellipsoidal origin height in synthetic test fixture',v_now);

    v_hash := encode(public.digest(convert_to('+proj=pipeline +step +proj=affine +s11=1 +s22=1 +s33=1','UTF8'),'sha256'),'hex');
    INSERT INTO design.base_map_version_transform_operation(
        transform_operation_id,base_map_version_id,transform_pipeline_id,
        stage_no,operation_name,definition_format,executable_definition,
        software_name,software_version,definition_sha256,provenance
    ) VALUES
      (9900240201,v_base_map_version_id,9900240101,1,'Synthetic ENU identity','PROJ_PIPELINE','+proj=pipeline +step +proj=affine +s11=1 +s22=1 +s33=1','PROJ','test-fixture',v_hash,'{"fixture_only":true}'::jsonb),
      (9900240202,v_base_map_version_id,9900240102,1,'Synthetic ENU identity inverse','PROJ_PIPELINE','+proj=pipeline +step +proj=affine +s11=1 +s22=1 +s33=1','PROJ','test-fixture',v_hash,'{"fixture_only":true}'::jsonb),
      (9900240203,v_base_map_version_id,9900240103,1,'WGS84 3D unavailable placeholder','OTHER_EXECUTABLE','UNAVAILABLE_TEST_FIXTURE_OPERATION','Navder test harness','1',encode(public.digest(convert_to('UNAVAILABLE_TEST_FIXTURE_OPERATION','UTF8'),'sha256'),'hex'),'{"fixture_only":true}'::jsonb),
      (9900240204,v_base_map_version_id,9900240104,1,'WGS84 3D inverse unavailable placeholder','OTHER_EXECUTABLE','UNAVAILABLE_TEST_FIXTURE_OPERATION','Navder test harness','1',encode(public.digest(convert_to('UNAVAILABLE_TEST_FIXTURE_OPERATION','UTF8'),'sha256'),'hex'),'{"fixture_only":true}'::jsonb);

    v_hash := encode(public.digest(v_payload,'sha256'),'hex');
    UPDATE design.base_map_version
       SET alignment_fingerprint_schema='NAVDER_ALIGNMENT_V1',
           alignment_fingerprint_payload=v_payload,
           alignment_fingerprint_sha256=v_hash,
           status='APPROVED',
           updated_at=v_now
     WHERE base_map_version_id=v_base_map_version_id;

    INSERT INTO design.event_map(event_map_id,event_id,base_map_id,name)
    VALUES (v_event_map_id,v_event_id,v_base_map_id,'TASK5 TEST EVENT MAP');

    INSERT INTO design.event_map_version(
        event_map_version_id,event_map_id,base_map_id,base_map_version_id,
        version_number,name,status,geometry_contract_version
    ) VALUES
      (v_emv_1,v_event_map_id,v_base_map_id,v_base_map_version_id,1,'TASK5 TEST VERSION 1','DRAFT','NAVDER_ENU_3D_V1'),
      (v_emv_2,v_event_map_id,v_base_map_id,v_base_map_version_id,2,'TASK5 TEST VERSION 2','DRAFT','NAVDER_ENU_3D_V1');

    -- Stable component identities. Existing Migration 023 ownership guards
    -- require the exact discriminator values shown below.
    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900241001,v_event_map_id,'NAVIGATION_LEVEL'),
      (9900241002,v_event_map_id,'NAVIGATION_LEVEL'),
      (9900241003,v_event_map_id,'NAVIGATION_LEVEL'),
      (9900241010,v_event_map_id,'JUNCTION'),
      (9900241011,v_event_map_id,'JUNCTION'),
      (9900241012,v_event_map_id,'JUNCTION'),
      (9900241020,v_event_map_id,'PATH'),
      (9900241021,v_event_map_id,'PATH_CONNECTOR'),
      (9900241022,v_event_map_id,'PATH_CONNECTOR'),
      (9900241030,v_event_map_id,'ZONE'),
      (9900241031,v_event_map_id,'ZONE_CONNECTOR'),
      (9900241032,v_event_map_id,'ZONE_CONNECTOR'),
      (9900241033,v_event_map_id,'ZONE_CONNECTOR'),
      (9900241040,v_event_map_id,'TERMINUS'),
      (9900241041,v_event_map_id,'TERMINUS'),
      (9900241050,v_event_map_id,'PATH'),
      (9900241051,v_event_map_id,'PATH_CONNECTOR'),
      (9900241052,v_event_map_id,'POI'),
      (9900241053,v_event_map_id,'TRAVERSAL_DESTINATION'),
      (9900241054,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241055,v_event_map_id,'ELEVATOR'),
      (9900241056,v_event_map_id,'PATH'),
      (9900241057,v_event_map_id,'PATH_CONNECTOR');

    -- Two levels in Version 1 and one level in Version 2.
    INSERT INTO design.navigation_level(
        navigation_level_id,event_id,event_map_id,event_map_version_id,
        map_component_identity_id,level_code,name,level_order
    ) VALUES
      (9900241101,v_event_id,v_event_map_id,v_emv_1,9900241001,'GROUND','Ground',1),
      (9900241102,v_event_id,v_event_map_id,v_emv_1,9900241002,'UPPER','Upper',2),
      (9900241103,v_event_id,v_event_map_id,v_emv_2,9900241003,'GROUND','Ground V2',1);

    -- Case 1: valid ENU navigation level and junction in the same version.
    INSERT INTO design.junction(
        junction_id,event_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES (
        9900241201,v_event_id,v_event_map_id,v_emv_1,
        9900241010,'Case 1 junction',ST_GeomFromEWKT('SRID=0;POINT Z(1 2 0)'),9900241101
    );
    RAISE NOTICE 'CASE 1 PASS: ENU junction references a level in the same Event Map Version';

    -- Case 2: an ENU junction with NULL navigation_level_id must be rejected.
    BEGIN
      INSERT INTO design.junction(
          junction_id,event_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,geometry,navigation_level_id
      ) VALUES (
          9900241202,v_event_id,v_event_map_id,v_emv_1,
          9900241011,'Case 2 invalid junction',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 0)'),NULL
      );
      RAISE EXCEPTION 'CASE 2 FAIL: ENU junction with NULL navigation_level_id was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 2 PASS: ENU junction with NULL navigation_level_id was rejected';
    END;

    -- Shared parents for cases 3, 4 and 6.
    INSERT INTO design.path(
        path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241301,v_event_id,'Case 3 path',v_event_map_id,v_emv_1,9900241020
    );

    INSERT INTO design.zone(
        zone_id,event_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,geometry
    ) VALUES (
        9900241302,v_event_id,'Case 3/6 multi-level zone',v_event_map_id,v_emv_1,
        9900241030,
        ST_GeomFromEWKT('SRID=0;POLYGON Z((0 0 0,10 0 0,10 10 0,0 10 0,0 0 0))')
    );

    -- Case 3: path connector, zone connector and terminus with valid level.
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES (
        9900241303,9900241301,v_event_map_id,v_emv_1,9900241021,
        'Case 3 path connector',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 0)'),9900241101
    );
    INSERT INTO design.zone_connector(
        zone_connector_id,zone_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,connector_type,geometry,navigation_level_id
    ) VALUES (
        9900241304,9900241302,v_event_map_id,v_emv_1,9900241031,
        'Case 3 ground access','ACCESS',ST_GeomFromEWKT('SRID=0;POINT Z(4 4 0)'),9900241101
    );
    INSERT INTO design.terminus(
        terminus_id,event_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,terminus_type,geometry,navigation_level_id
    ) VALUES (
        9900241305,v_event_id,v_event_map_id,v_emv_1,9900241040,
        'Case 3 terminus','END',ST_GeomFromEWKT('SRID=0;POINT Z(5 5 0)'),9900241101
    );
    RAISE NOTICE 'CASE 3 PASS: path connector, zone connector and terminus accept valid level membership';

    -- Case 4: each of the three graph anchors must reject NULL membership.
    BEGIN
      INSERT INTO design.path_connector(
          path_connector_id,path_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,geometry,navigation_level_id
      ) VALUES (
          9900241311,9900241301,v_event_map_id,v_emv_1,9900241022,
          'Case 4 invalid path connector',ST_GeomFromEWKT('SRID=0;POINT Z(6 6 0)'),NULL
      );
      RAISE EXCEPTION 'CASE 4 FAIL: path connector with NULL level was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 4a PASS: path connector with NULL level was rejected';
    END;

    BEGIN
      INSERT INTO design.zone_connector(
          zone_connector_id,zone_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,connector_type,geometry,navigation_level_id
      ) VALUES (
          9900241312,9900241302,v_event_map_id,v_emv_1,9900241033,
          'Case 4 invalid zone connector','ACCESS',ST_GeomFromEWKT('SRID=0;POINT Z(7 7 0)'),NULL
      );
      RAISE EXCEPTION 'CASE 4 FAIL: zone connector with NULL level was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 4b PASS: zone connector with NULL level was rejected';
    END;

    BEGIN
      INSERT INTO design.terminus(
          terminus_id,event_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,terminus_type,geometry,navigation_level_id
      ) VALUES (
          9900241313,v_event_id,v_event_map_id,v_emv_1,9900241041,
          'Case 4 invalid terminus','END',ST_GeomFromEWKT('SRID=0;POINT Z(8 8 0)'),NULL
      );
      RAISE EXCEPTION 'CASE 4 FAIL: terminus with NULL level was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 4c PASS: terminus with NULL level was rejected';
    END;

    -- Case 5: level from another Event Map Version must fail the composite FK.
    BEGIN
      INSERT INTO design.junction(
          junction_id,event_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,geometry,navigation_level_id
      ) VALUES (
          9900241320,v_event_id,v_event_map_id,v_emv_1,
          9900241012,'Case 5 cross-version junction',
          ST_GeomFromEWKT('SRID=0;POINT Z(9 9 0)'),9900241103
      );
      RAISE EXCEPTION 'CASE 5 FAIL: cross-version navigation-level reference was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
      RAISE NOTICE 'CASE 5 PASS: cross-version navigation-level reference was rejected by the composite FK';
    END;

    -- Case 6: one zone has connectors on two distinct levels.
    INSERT INTO design.zone_connector(
        zone_connector_id,zone_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,connector_type,geometry,navigation_level_id
    ) VALUES (
        9900241330,9900241302,v_event_map_id,v_emv_1,9900241032,
        'Case 6 upper access','ACCESS',ST_GeomFromEWKT('SRID=0;POINT Z(8 8 4)'),9900241102
    );
    SELECT count(DISTINCT navigation_level_id) INTO v_count
      FROM design.zone_connector
     WHERE zone_id=9900241302 AND event_map_version_id=v_emv_1;
    IF v_count<>2 THEN
      RAISE EXCEPTION 'CASE 6 FAIL: expected two connectors on two levels; found % distinct levels',v_count;
    END IF;
    RAISE NOTICE 'CASE 6 PASS: one zone has connectors on two different navigation levels';

    -- Case 7: zone itself must not have a navigation_level_id column.
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
       WHERE table_schema='design' AND table_name='zone' AND column_name='navigation_level_id'
    ) THEN
      RAISE EXCEPTION 'CASE 7 FAIL: design.zone unexpectedly has navigation_level_id';
    END IF;
    RAISE NOTICE 'CASE 7 STRUCTURAL PASS: design.zone has no navigation_level_id column';
    RAISE NOTICE 'CASE 7 DATA-PRESERVATION LIMITATION: the supplied test database was empty before this migration, so absence of historical backfill cannot be demonstrated by before/after row comparison here; the migration source contains no UPDATE/backfill of the legacy navigation component tables.';

    -- Case 8 correction: Migration 023 already requires every NEW component
    -- INSERT to provide event_map_id, event_map_version_id and identity. The
    -- Task 5 geometry guard independently rejects a new unversioned INSERT.
    BEGIN
      INSERT INTO design.junction(junction_id,event_id,name,geometry)
      VALUES (9900241401,v_event_id,'Case 8 unversioned insert',
              ST_GeomFromEWKT('SRID=0;POINT Z(10 10 0)'));
      RAISE EXCEPTION 'CASE 8 SPEC DEFECT: a new unversioned legacy junction INSERT unexpectedly succeeded';
    EXCEPTION WHEN check_violation OR not_null_violation THEN
      RAISE NOTICE 'CASE 8 INSERT EXPECTATION CORRECTED: a new unversioned component INSERT is rejected, consistent with the Migration 023 baseline; the current specification must not require it to pass';
    END;

    SELECT count(*) INTO v_count
      FROM design.junction
     WHERE event_map_version_id IS NULL;
    IF v_count<>0 THEN
      RAISE NOTICE 'CASE 8 UPDATE NOT RUN: % legacy unversioned junction rows exist, but the empty baseline did not provide a pre-Migration 024 legacy fixture.',v_count;
    ELSE
      RAISE NOTICE 'CASE 8 UPDATE NOT TESTABLE HERE: no pre-existing legacy unversioned junction rows are available in this empty test database.';
    END IF;

    RAISE NOTICE 'TASK 5 CASES 1–7 EXECUTED BY THIS SCRIPT; CASE 8 INSERT BEHAVIOUR CORRECTED AND LEGACY UPDATE REQUIRES A PRE-MIGRATION FIXTURE.';
END;
$task5_cases_01_08$;


-- Cases 9–12: elevator stop/connector consistency.
-- Reuse the same rolled-back synthetic event/version fixture from cases 1–8.
DO $task5_cases_09_12$
DECLARE
    v_event_id bigint := 9900240001;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_poi_type_id bigint;
    v_elevator_id bigint := 9900241501;
    v_traversal_destination_id bigint := 9900241502;
    v_traversal_path_id bigint := 9900241503;
    v_stop_ground_id bigint := 9900241504;
    v_stop_upper_id bigint := 9900241505;
BEGIN
    INSERT INTO design.path(
        path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241510,v_event_id,'Case 11 version 2 path',v_event_map_id,v_emv_2,9900241056
    );
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES (
        9900241511,9900241510,v_event_map_id,v_emv_2,9900241057,
        'Case 11 version 2 connector',ST_GeomFromEWKT('SRID=0;POINT Z(20 20 0)'),9900241103
    );

    SELECT poi_type_id INTO v_poi_type_id
      FROM design.poi_type ORDER BY poi_type_id LIMIT 1;
    IF NOT FOUND THEN
        -- Keep the test self-contained even where reference data has not been seeded.
        INSERT INTO design.poi_type(poi_type_id,code,name)
        VALUES (9900241590,'TASK5_TEST_ONLY','Task 5 test-only POI type');
        v_poi_type_id := 9900241590;
    END IF;

    INSERT INTO design.poi(
        poi_id,event_id,name,poi_type_id,geometry,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241520,v_event_id,'Task 5 elevator test destination',v_poi_type_id,
        ST_MakePoint(0,0,0),v_event_map_id,v_emv_1,9900241052
    );
    INSERT INTO design.traversal_destination(
        traversal_destination_id,poi_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        v_traversal_destination_id,9900241520,'Task 5 elevator test destination',
        v_event_map_id,v_emv_1,9900241053
    );
    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        v_traversal_path_id,'Task 5 elevator traversal',9900241303,v_traversal_destination_id,
        v_event_map_id,v_emv_1,9900241054
    );
    INSERT INTO design.elevator(
        elevator_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        v_elevator_id,v_traversal_path_id,'Task 5 test elevator',v_event_map_id,v_emv_1,9900241055
    );

    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES (
        9900241530,9900241301,v_event_map_id,v_emv_1,9900241051,
        'Case 9 upper-level elevator connector',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),9900241102
    );

    INSERT INTO design.elevator_stop(
        elevator_stop_id,event_map_id,event_map_version_id,elevator_id,
        navigation_level_id,path_connector_id,stop_sequence
    ) VALUES
      (v_stop_ground_id,v_event_map_id,v_emv_1,v_elevator_id,9900241101,9900241303,1),
      (v_stop_upper_id,v_event_map_id,v_emv_1,v_elevator_id,9900241102,9900241530,2);
    RAISE NOTICE 'CASE 9 PASS: elevator stops use connectors matching their Event Map Version and navigation levels';

    BEGIN
      UPDATE design.elevator_stop
         SET path_connector_id=9900241530
       WHERE elevator_stop_id=v_stop_ground_id;
      RAISE EXCEPTION 'CASE 10 FAIL: same-version connector on a different level was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
      RAISE NOTICE 'CASE 10 PASS: same-version connector on a different level was rejected by elevator_stop_connector_level_fk';
    END;

    BEGIN
      UPDATE design.elevator_stop
         SET path_connector_id=9900241511
       WHERE elevator_stop_id=v_stop_ground_id;
      RAISE EXCEPTION 'CASE 11 FAIL: connector from another Event Map Version was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
      RAISE NOTICE 'CASE 11 PASS: connector from another Event Map Version was rejected by the composite foreign key';
    END;

    BEGIN
      UPDATE design.path_connector SET navigation_level_id=9900241102
       WHERE event_map_version_id=v_emv_1 AND path_connector_id=9900241303;
      RAISE EXCEPTION 'CASE 12 FAIL: connector level changed while an elevator stop referenced it';
    EXCEPTION WHEN restrict_violation OR foreign_key_violation THEN
      RAISE NOTICE 'CASE 12 PASS: referenced connector level change was rejected by the FK';
    END;

    IF NOT EXISTS (
        SELECT 1 FROM design.path_connector
         WHERE event_map_version_id=v_emv_1 AND path_connector_id=9900241303
           AND navigation_level_id=9900241101
    ) THEN
        RAISE EXCEPTION 'CASE 12 FAIL: connector level was not preserved after rejected update';
    END IF;
    RAISE NOTICE 'CASE 12 STATE CHECK PASS: referenced connector retains its original navigation level';
END;
$task5_cases_09_12$;

ROLLBACK;
