-- Navder Studio — Migration 024 Task 5
-- Focused behavioural tests: cases 23–28 only
-- Target: navder_migration_test (PostgreSQL 18.6)
-- Synthetic fixture only; all changes are rolled back.
-- Requires the post-Migration 024 schema represented by the supplied schema dump.
-- Run with: psql -X -v ON_ERROR_STOP=1 -d navder_migration_test -f navder_migration_024_task5_cases_23_28_focused.sql

\set ON_ERROR_STOP on

BEGIN;

DO $task5_cases_23_28$
DECLARE
    v_event_id bigint := 9900240001;
    v_base_map_id bigint := 9900240002;
    v_base_map_version_id bigint := 9900240003;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_now timestamptz := clock_timestamp();
    v_payload bytea := convert_to('NAVDER_TASK5_CASES_23_28_SYNTHETIC_FIXTURE_ONLY', 'UTF8');
    v_hash text;
    v_count integer;
    v_poi_type_id bigint;
    v_pass boolean;
BEGIN
    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION 'Task 5 test harness is restricted to navder_migration_test; current database is %', current_database();
    END IF;

    -- Guard against accidental collision with existing records.
    IF EXISTS (SELECT 1 FROM design.event WHERE event_id=v_event_id)
       OR EXISTS (SELECT 1 FROM design.base_map WHERE base_map_id=v_base_map_id)
       OR EXISTS (SELECT 1 FROM design.base_map_version WHERE base_map_version_id=v_base_map_version_id)
       OR EXISTS (SELECT 1 FROM design.event_map WHERE event_map_id=v_event_map_id)
       OR EXISTS (SELECT 1 FROM design.event_map_version WHERE event_map_version_id IN (v_emv_1,v_emv_2))
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241001 AND 9900241096)
       OR EXISTS (SELECT 1 FROM design.path WHERE path_id IN (9900241301,9900241302,9900241303))
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id BETWEEN 9900241700 AND 9900241706)
       OR EXISTS (SELECT 1 FROM design.poi WHERE poi_id=9900241520)
       OR EXISTS (SELECT 1 FROM design.poi_type WHERE poi_type_id=9900241590)
       OR EXISTS (SELECT 1 FROM design.traversal_destination WHERE traversal_destination_id IN (9900241502,9900241507))
       OR EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id BETWEEN 9900241504 AND 9900241506)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241650 AND 9900241654)
       OR EXISTS (SELECT 1 FROM design.staircase WHERE staircase_id BETWEEN 9900241655 AND 9900241661)
       OR EXISTS (SELECT 1 FROM design.flight WHERE flight_id BETWEEN 9900241656 AND 9900241663)
       OR EXISTS (SELECT 1 FROM design.poi WHERE poi_id=9900241521)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241720 AND 9900241728)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241201 AND 9900241239) THEN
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
      (9900241041,v_event_map_id,'TERMINUS');

    -- Two levels in Version 1 and one level in Version 2.
    INSERT INTO design.navigation_level(
        navigation_level_id,event_id,event_map_id,event_map_version_id,
        map_component_identity_id,level_code,name,level_order
    ) VALUES
      (9900241101,v_event_id,v_event_map_id,v_emv_1,9900241001,'GROUND','Ground',1),
      (9900241102,v_event_id,v_event_map_id,v_emv_1,9900241002,'UPPER','Upper',2),
      (9900241103,v_event_id,v_event_map_id,v_emv_2,9900241003,'GROUND','Ground V2',1);


    -- Minimal path/traversal fixture required by the ramp parent FK. Reuse the
    -- stable PATH and PATH_CONNECTOR identities already created above.
    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900241051,v_event_map_id,'PATH_CONNECTOR'),
      (9900241052,v_event_map_id,'POI'),
      (9900241053,v_event_map_id,'TRAVERSAL_DESTINATION'),
      (9900241054,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241060,v_event_map_id,'RAMP'),
      (9900241061,v_event_map_id,'PATH_SEGMENT'),
      (9900241062,v_event_map_id,'RAMP'),
      (9900241063,v_event_map_id,'PATH_SEGMENT'),
      (9900241064,v_event_map_id,'RAMP'),
      (9900241065,v_event_map_id,'PATH_SEGMENT'),
      (9900241066,v_event_map_id,'RAMP'),
      (9900241067,v_event_map_id,'PATH_SEGMENT'),
      (9900241068,v_event_map_id,'PATH_SEGMENT'),
      (9900241070,v_event_map_id,'RAMP'),
      (9900241071,v_event_map_id,'PATH_SEGMENT'),
      (9900241072,v_event_map_id,'PATH_SEGMENT'),
      (9900241073,v_event_map_id,'RAMP'),
      (9900241074,v_event_map_id,'PATH_SEGMENT'),
      (9900241075,v_event_map_id,'RAMP'),
      (9900241076,v_event_map_id,'PATH_SEGMENT'),
      (9900241077,v_event_map_id,'PATH_SEGMENT'),
      (9900241078,v_event_map_id,'RAMP'),
      (9900241079,v_event_map_id,'PATH_SEGMENT'),
      (9900241080,v_event_map_id,'PATH_SEGMENT'),
      (9900241081,v_event_map_id,'PATH_SEGMENT'),
      (9900241082,v_event_map_id,'STAIRCASE'),
      (9900241083,v_event_map_id,'FLIGHT'),
      (9900241084,v_event_map_id,'PATH_SEGMENT'),
      (9900241085,v_event_map_id,'PATH_SEGMENT'),
      (9900241086,v_event_map_id,'PATH_SEGMENT'),
      (9900241087,v_event_map_id,'ESCALATOR'),
      (9900241088,v_event_map_id,'PATH_SEGMENT'),
      (9900241089,v_event_map_id,'PATH_SEGMENT'),
      (9900241090,v_event_map_id,'PATH_SEGMENT'),
      (9900241091,v_event_map_id,'RAMP'),
      (9900241092,v_event_map_id,'PATH_SEGMENT'),
      (9900241093,v_event_map_id,'PATH_SEGMENT'),
      (9900241094,v_event_map_id,'RAMP'),
      (9900241095,v_event_map_id,'PATH_SEGMENT'),
      (9900241096,v_event_map_id,'PATH_SEGMENT');

    INSERT INTO design.path(
        path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241301,v_event_id,'Task 5 transition test path',v_event_map_id,v_emv_1,9900241020
    );
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241303,9900241301,v_event_map_id,v_emv_1,9900241021,
       'Transition from landing',ST_GeomFromEWKT('SRID=0;POINT Z(1 1 0)'),9900241101),
      (9900241530,9900241301,v_event_map_id,v_emv_1,9900241051,
       'Transition to landing',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),9900241102);

    SELECT poi_type_id INTO v_poi_type_id
      FROM design.poi_type ORDER BY poi_type_id LIMIT 1;
    IF NOT FOUND THEN
      INSERT INTO design.poi_type(poi_type_id,code,name)
      VALUES (9900241590,'TASK5_TEST_ONLY','Task 5 test-only POI type');
      v_poi_type_id := 9900241590;
    END IF;
    INSERT INTO design.poi(
        poi_id,event_id,name,poi_type_id,geometry,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241520,v_event_id,'Task 5 transition destination',v_poi_type_id,
        ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),v_event_map_id,v_emv_1,9900241052
    );
    INSERT INTO design.traversal_destination(
        traversal_destination_id,poi_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241502,9900241520,'Task 5 transition destination',
        v_event_map_id,v_emv_1,9900241053
    );
    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241503,'Task 5 transition traversal',9900241303,9900241502,
        v_event_map_id,v_emv_1,9900241054
    );



    -- Additional identities for Cases 23–28. All IDs are isolated to this
    -- transaction and are rolled back at the end of the script.
    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900241201,v_event_map_id,'RAMP'),
      (9900241202,v_event_map_id,'RAMP'),
      (9900241203,v_event_map_id,'RAMP'),
      (9900241204,v_event_map_id,'PATH'),
      (9900241205,v_event_map_id,'PATH_CONNECTOR'),
      (9900241206,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241207,v_event_map_id,'PATH_SEGMENT'),
      (9900241208,v_event_map_id,'RAMP'),
      (9900241209,v_event_map_id,'PATH_CONNECTOR'),
      (9900241210,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241211,v_event_map_id,'PATH_SEGMENT'),
      (9900241212,v_event_map_id,'RAMP'),
      (9900241213,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241214,v_event_map_id,'POI'),
      (9900241215,v_event_map_id,'TRAVERSAL_DESTINATION'),
      (9900241216,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241217,v_event_map_id,'RAMP'),
      (9900241218,v_event_map_id,'PATH_SEGMENT'),
      (9900241219,v_event_map_id,'STAIRCASE'),
      (9900241220,v_event_map_id,'FLIGHT'),
      (9900241221,v_event_map_id,'FLIGHT'),
      (9900241222,v_event_map_id,'PATH_CONNECTOR'),
      (9900241223,v_event_map_id,'PATH_CONNECTOR'),
      (9900241224,v_event_map_id,'PATH_SEGMENT'),
      (9900241225,v_event_map_id,'PATH_SEGMENT'),
      (9900241226,v_event_map_id,'STAIRCASE'),
      (9900241227,v_event_map_id,'FLIGHT'),
      (9900241228,v_event_map_id,'FLIGHT'),
      (9900241229,v_event_map_id,'PATH_SEGMENT'),
      (9900241230,v_event_map_id,'PATH_SEGMENT'),
      (9900241231,v_event_map_id,'STAIRCASE'),
      (9900241232,v_event_map_id,'FLIGHT'),
      (9900241233,v_event_map_id,'FLIGHT'),
      (9900241234,v_event_map_id,'PATH_SEGMENT'),
      (9900241235,v_event_map_id,'PATH_SEGMENT'),
      (9900241236,v_event_map_id,'PATH_CONNECTOR'),
      (9900241237,v_event_map_id,'PATH_CONNECTOR'),
      (9900241238,v_event_map_id,'PATH'),
      (9900241239,v_event_map_id,'PATH_CONNECTOR');

    -- Version-2 path/connector used only to prove the composite landing FK
    -- rejects a connector from a different Event Map Version.
    INSERT INTO design.path(path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241302,v_event_id,'Task 5 Version 2 connector path',v_event_map_id,v_emv_2,9900241238);
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES (
        9900241706,9900241302,v_event_map_id,v_emv_2,9900241237,
        'Version 2 foreign connector',ST_GeomFromEWKT('SRID=0;POINT Z(1 1 0)'),9900241103
    );

    -- A second path and connector for Case 25. The traversal starts on this
    -- path, while the ramp's independent landing connectors remain on 1301.
    INSERT INTO design.path(path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241303,v_event_id,'Task 5 alternate transition path',v_event_map_id,v_emv_1,9900241204);
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241700,9900241303,v_event_map_id,v_emv_1,9900241205,
       'Alternate path start',ST_GeomFromEWKT('SRID=0;POINT Z(1 1 0)'),9900241101),
      (9900241701,9900241301,v_event_map_id,v_emv_1,9900241209,
       'Alternate traversal start on transition path',ST_GeomFromEWKT('SRID=0;POINT Z(0 0 0)'),9900241101),
      (9900241702,9900241301,v_event_map_id,v_emv_1,9900241222,
       'Shared staircase landing',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 2)'),9900241102),
      (9900241703,9900241301,v_event_map_id,v_emv_1,9900241223,
       'Staircase final landing',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),9900241101),
      (9900241704,9900241301,v_event_map_id,v_emv_1,9900241239,
       'Different connector at shared landing, same level',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 2)'),9900241102),
      (9900241705,9900241301,v_event_map_id,v_emv_1,9900241236,
       'Different connector at shared landing, different level',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 2)'),9900241101);

    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241504,'Case 25 alternate path traversal',9900241700,9900241502,v_event_map_id,v_emv_1,9900241206),
      (9900241505,'Case 26 independent outer start traversal',9900241701,9900241502,v_event_map_id,v_emv_1,9900241210);

    -- Case 27 deliberately uses a destination POI with no poi_path_connector
    -- association to the transition's independent to-landing connector.
    INSERT INTO design.poi(
        poi_id,event_id,name,poi_type_id,geometry,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241521,v_event_id,'Unassociated transition destination POI',v_poi_type_id,
        ST_GeomFromEWKT('SRID=0;POINT Z(8 8 8)'),v_event_map_id,v_emv_1,9900241214
    );
    INSERT INTO design.traversal_destination(
        traversal_destination_id,poi_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241507,9900241521,'Unassociated transition destination',v_event_map_id,v_emv_1,9900241215
    );
    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241506,'Case 27 unrelated POI destination traversal',9900241303,9900241507,
        v_event_map_id,v_emv_1,9900241216
    );

    -- Case 23: composite landing FK rejects a connector whose actual level
    -- differs from the transition's declared from-level.
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (9900241650,9900241503,'Case 23 wrong-level landing connector',v_event_map_id,v_emv_1,
                9900241201,9900241101,9900241102,true,true,9900241530,9900241530,0.05);
      RAISE EXCEPTION 'CASE 23 FAIL: connector on the wrong navigation level was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
      RAISE NOTICE 'CASE 23 PASS: connector on the wrong navigation level was rejected by the landing FK';
    END;

    -- Case 24: a connector from Version 2 cannot be used by a Version 1 ramp.
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (9900241651,9900241503,'Case 24 foreign-version landing connector',v_event_map_id,v_emv_1,
                9900241202,9900241101,9900241102,true,true,9900241706,9900241530,0.05);
      RAISE EXCEPTION 'CASE 24 FAIL: connector from another Event Map Version was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
      RAISE NOTICE 'CASE 24 PASS: connector from another Event Map Version was rejected by the composite landing FK';
    END;

    -- Case 25: the association guard accepts a segment on the traversal's
    -- outer path, but deferred validation rejects because the transition's
    -- own landing connectors are on a different path.
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (9900241652,9900241504,'Case 25 transition linework on different path',v_event_map_id,v_emv_1,
                9900241203,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES (
          9900241720,9900241303,1,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),v_event_map_id,v_emv_1,9900241207
      );
      INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241652,9900241720,1);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 25 FAIL: transition segment on a different path was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 25 PASS: transition segment on a different path from its landing connectors was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- Case 26: the traversal's outer start connector differs from the ramp's
    -- independent from connector, while both remain on the same path.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241653,9900241505,'Case 26 independent ramp from landing',v_event_map_id,v_emv_1,
              9900241208,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241721,9900241301,25,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),v_event_map_id,v_emv_1,9900241211
    );
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241653,9900241721,1);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 26 PASS: traversal outer start connector differs from the ramp independent from connector';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- Case 27: the traversal destination POI is deliberately not associated
    -- with the ramp's independent to connector. Database landing validation
    -- remains concerned with the transition's own connectors and linework.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241654,9900241506,'Case 27 destination POI not attached to transition landing',v_event_map_id,v_emv_1,
              9900241217,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241722,9900241301,27,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),v_event_map_id,v_emv_1,9900241218
    );
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241654,9900241722,1);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    IF EXISTS (
      SELECT 1 FROM design.poi_path_connector
       WHERE event_map_version_id=v_emv_1 AND poi_id=9900241521 AND path_connector_id=9900241530
    ) THEN
      RAISE EXCEPTION 'CASE 27 FAIL: fixture unexpectedly associates destination POI with transition to connector';
    END IF;
    RAISE NOTICE 'CASE 27 PASS: database transition-landing validation accepts a destination POI not associated with the independent to connector';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- Case 28A: consecutive flights share the exact connector ID and level.
    -- Each approval attempt is rolled back to DRAFT in a local subtransaction,
    -- allowing the two negative variants to exercise the same real approval
    -- trigger independently.
    v_pass := false;
    BEGIN
      INSERT INTO design.staircase(staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id)
      VALUES (9900241655,9900241503,'Case 28A shared connector staircase',v_event_map_id,v_emv_1,9900241219);
      INSERT INTO design.flight(
          flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,map_component_identity_id,
          from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
          from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
      ) VALUES
        (9900241656,9900241655,1,'Case 28A flight one',v_event_map_id,v_emv_1,9900241220,9900241101,9900241102,true,true,9900241303,9900241702,0.05),
        (9900241657,9900241655,2,'Case 28A flight two',v_event_map_id,v_emv_1,9900241221,9900241102,9900241101,true,true,9900241702,9900241703,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241723,9900241301,30,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241224),
        (9900241724,9900241301,31,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241225);
      INSERT INTO design.flight_path_segment(event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241656,9900241723,1),
             (v_event_map_id,v_emv_1,9900241657,9900241724,1);
      SET CONSTRAINTS design.flight_transition_geometry_deferred, design.flight_transition_segments_geometry_deferred IMMEDIATE;
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE28_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 28A PASS: consecutive staircase flights sharing the same connector identity and level were approved';
    ELSE
      RAISE EXCEPTION 'CASE 28A FAIL: valid consecutive flights sharing a connector identity and level were not approved';
    END IF;

    -- Case 28B: geometrically coincident connectors with different IDs and
    -- the same level must be rejected by the approval boundary.
    v_pass := false;
    BEGIN
      INSERT INTO design.staircase(staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id)
      VALUES (9900241658,9900241503,'Case 28B different connector staircase',v_event_map_id,v_emv_1,9900241226);
      INSERT INTO design.flight(
          flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,map_component_identity_id,
          from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
          from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
      ) VALUES
        (9900241659,9900241658,1,'Case 28B flight one',v_event_map_id,v_emv_1,9900241227,9900241101,9900241102,true,true,9900241303,9900241702,0.05),
        (9900241660,9900241658,2,'Case 28B flight two',v_event_map_id,v_emv_1,9900241228,9900241102,9900241101,true,true,9900241704,9900241703,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241725,9900241301,32,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241229),
        (9900241726,9900241301,33,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241230);
      INSERT INTO design.flight_path_segment(event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241659,9900241725,1),
             (v_event_map_id,v_emv_1,9900241660,9900241726,1);
      SET CONSTRAINTS design.flight_transition_geometry_deferred, design.flight_transition_segments_geometry_deferred IMMEDIATE;
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE28_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF NOT v_pass THEN
      RAISE NOTICE 'CASE 28B PASS: consecutive flights with different connector IDs were rejected even at coincident geometry';
    ELSE
      RAISE EXCEPTION 'CASE 28B FAIL: consecutive flights with different connector IDs were approved';
    END IF;

    -- Case 28C: consecutive flights declare different levels at their hand-off.
    v_pass := false;
    BEGIN
      INSERT INTO design.staircase(staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id)
      VALUES (9900241661,9900241503,'Case 28C mismatched level staircase',v_event_map_id,v_emv_1,9900241231);
      INSERT INTO design.flight(
          flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,map_component_identity_id,
          from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
          from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
      ) VALUES
        (9900241662,9900241661,1,'Case 28C flight one',v_event_map_id,v_emv_1,9900241232,9900241101,9900241102,true,true,9900241303,9900241702,0.05),
        (9900241663,9900241661,2,'Case 28C flight two',v_event_map_id,v_emv_1,9900241233,9900241101,9900241102,true,true,9900241705,9900241530,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241727,9900241301,34,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241234),
        (9900241728,9900241301,35,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241235);
      INSERT INTO design.flight_path_segment(event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241662,9900241727,1),
             (v_event_map_id,v_emv_1,9900241663,9900241728,1);
      SET CONSTRAINTS design.flight_transition_geometry_deferred, design.flight_transition_segments_geometry_deferred IMMEDIATE;
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE28_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF NOT v_pass THEN
      RAISE NOTICE 'CASE 28C PASS: consecutive flights with mismatched hand-off levels were rejected';
    ELSE
      RAISE EXCEPTION 'CASE 28C FAIL: consecutive flights with mismatched hand-off levels were approved';
    END IF;


END;
$task5_cases_23_28$;

ROLLBACK;
