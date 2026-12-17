-- Navder Studio — Migration 024 Task 5
-- Regression harness: regression fixtures 29–36 plus focused behavioural tests 37–44
-- Target: navder_migration_test (PostgreSQL 18.6)
-- Synthetic fixtures only; this setup commits a dedicated Case 45 race fixture in navder_migration_test.
-- Requires the post-Migration 024 schema represented by the supplied schema dump.
-- Run with: psql -X -v ON_ERROR_STOP=1 -d navder_migration_test -f navder_migration_024_task5_case45_setup.sql

\set ON_ERROR_STOP on

BEGIN;

DO $task5_cases_37_44$
DECLARE
    v_event_id bigint := 9900240001;
    v_base_map_id bigint := 9900240002;
    v_base_map_version_id bigint := 9900240003;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_now timestamptz := clock_timestamp();
    v_payload bytea := convert_to('NAVDER_NAVDER_TASK5_CASES_37_44_SYNTHETIC_FIXTURE_ONLY', 'UTF8');
    v_hash text;
    v_count integer;
    v_poi_type_id bigint;
    v_pass boolean;
    v_error text;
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
       OR EXISTS (SELECT 1 FROM design.path WHERE path_id IN (9900241301,9900241302,9900241303,9900241304,9900241305,9900241306,9900241307))
       OR EXISTS (SELECT 1 FROM design.junction WHERE junction_id BETWEEN 9900241960 AND 9900241963)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241964 AND 9900241965)
       OR EXISTS (SELECT 1 FROM design.crossing WHERE crossing_id BETWEEN 9900241966 AND 9900241967)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241318 AND 9900241328)
       OR EXISTS (SELECT 1 FROM design.navigation_level WHERE navigation_level_id=9900241104)
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id BETWEEN 9900241700 AND 9900241706)
       OR EXISTS (SELECT 1 FROM design.poi WHERE poi_id=9900241520)
       OR EXISTS (SELECT 1 FROM design.poi_type WHERE poi_type_id=9900241590)
       OR EXISTS (SELECT 1 FROM design.traversal_destination WHERE traversal_destination_id IN (9900241502,9900241507))
       OR EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id BETWEEN 9900241504 AND 9900241506)
       OR EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id BETWEEN 9900241950 AND 9900241952)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241650 AND 9900241654)
       OR EXISTS (SELECT 1 FROM design.staircase WHERE staircase_id BETWEEN 9900241655 AND 9900241661)
       OR EXISTS (SELECT 1 FROM design.flight WHERE flight_id BETWEEN 9900241656 AND 9900241663)
       OR EXISTS (SELECT 1 FROM design.poi WHERE poi_id=9900241521)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241720 AND 9900241728)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241201 AND 9900241239)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241250 AND 9900241270)
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id BETWEEN 9900241820 AND 9900241831)
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id BETWEEN 9900241940 AND 9900241951)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241811 AND 9900241816)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241930 AND 9900241939)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id=9900241943)
       OR EXISTS (SELECT 1 FROM design.staircase WHERE staircase_id=9900241993)
       OR EXISTS (SELECT 1 FROM design.flight WHERE flight_id=9900241991)
       OR EXISTS (SELECT 1 FROM design.escalator WHERE escalator_id=9900241992)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241330 AND 9900241335)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241801 AND 9900241805)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241920 AND 9900241924)
       OR EXISTS (SELECT 1 FROM design.elevator WHERE elevator_id=9900241840)
       OR EXISTS (SELECT 1 FROM design.elevator_stop WHERE elevator_stop_id BETWEEN 9900241850 AND 9900241851)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241271 AND 9900241282)
       OR EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900241290 AND 9900241317)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241901 AND 9900241906)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241911 AND 9900241914)
       THEN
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
      (9900241328,v_event_map_id,'NAVIGATION_LEVEL'),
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

    -- Two levels in each Event Map Version.
    INSERT INTO design.navigation_level(
        navigation_level_id,event_id,event_map_id,event_map_version_id,
        map_component_identity_id,level_code,name,level_order
    ) VALUES
      (9900241101,v_event_id,v_event_map_id,v_emv_1,9900241001,'GROUND','Ground',1),
      (9900241102,v_event_id,v_event_map_id,v_emv_1,9900241002,'UPPER','Upper',2),
      (9900241103,v_event_id,v_event_map_id,v_emv_2,9900241003,'GROUND','Ground V2',1),
      (9900241104,v_event_id,v_event_map_id,v_emv_2,9900241328,'UPPER','Upper V2',2);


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

    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900241318,v_event_map_id,'PATH'),
      (9900241319,v_event_map_id,'PATH_SEGMENT'),
      (9900241320,v_event_map_id,'JUNCTION'),
      (9900241321,v_event_map_id,'JUNCTION'),
      (9900241322,v_event_map_id,'CROSSING'),
      (9900241323,v_event_map_id,'PATH'),
      (9900241324,v_event_map_id,'PATH_SEGMENT'),
      (9900241325,v_event_map_id,'JUNCTION'),
      (9900241326,v_event_map_id,'JUNCTION'),
      (9900241327,v_event_map_id,'CROSSING');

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
      (9900241239,v_event_map_id,'PATH_CONNECTOR'),
      (9900241250,v_event_map_id,'RAMP'),
      (9900241251,v_event_map_id,'PATH_SEGMENT'),
      (9900241252,v_event_map_id,'RAMP'),
      (9900241253,v_event_map_id,'RAMP'),
      (9900241254,v_event_map_id,'PATH_SEGMENT'),
      (9900241255,v_event_map_id,'PATH_SEGMENT'),
      (9900241256,v_event_map_id,'RAMP'),
      (9900241257,v_event_map_id,'RAMP'),
      (9900241258,v_event_map_id,'PATH_SEGMENT'),
      (9900241259,v_event_map_id,'PATH_SEGMENT'),
      (9900241260,v_event_map_id,'PATH_CONNECTOR'),
      (9900241261,v_event_map_id,'PATH_CONNECTOR'),
      (9900241262,v_event_map_id,'PATH_CONNECTOR'),
      (9900241263,v_event_map_id,'PATH_CONNECTOR'),
      (9900241264,v_event_map_id,'PATH_CONNECTOR'),
      (9900241265,v_event_map_id,'PATH_SEGMENT'),
      (9900241266,v_event_map_id,'PATH_CONNECTOR'),
      (9900241267,v_event_map_id,'PATH_CONNECTOR'),
      (9900241268,v_event_map_id,'ELEVATOR'),
      (9900241269,v_event_map_id,'PATH_CONNECTOR'),
      (9900241270,v_event_map_id,'PATH_CONNECTOR'),
      (9900241271,v_event_map_id,'RAMP'),
      (9900241272,v_event_map_id,'RAMP'),
      (9900241273,v_event_map_id,'PATH_SEGMENT'),
      (9900241274,v_event_map_id,'PATH_SEGMENT'),
      (9900241275,v_event_map_id,'RAMP'),
      (9900241276,v_event_map_id,'RAMP'),
      (9900241277,v_event_map_id,'PATH_SEGMENT'),
      (9900241278,v_event_map_id,'PATH_SEGMENT'),
      (9900241279,v_event_map_id,'RAMP'),
      (9900241280,v_event_map_id,'RAMP'),
      (9900241281,v_event_map_id,'PATH_SEGMENT'),
      (9900241282,v_event_map_id,'PATH_SEGMENT');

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


    -- Case 29A: mutate transition geometry after association. Approval must
    -- revalidate the current geometry even though the transition row is untouched.
    v_pass := false;
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (9900241801,9900241503,'Case 29A geometry revalidation ramp',
                v_event_map_id,v_emv_1,9900241250,9900241101,9900241102,
                true,true,9900241303,9900241530,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
          event_map_version_id,map_component_identity_id
      ) VALUES (
          9900241811,9900241301,80,'NORMAL',
          ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),
          v_event_map_id,v_emv_1,9900241251
      );
      INSERT INTO design.ramp_path_segment(
          event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
      ) VALUES (v_event_map_id,v_emv_1,9900241801,9900241811,1);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred,
                      design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      UPDATE design.path_segment
         SET geometry=ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3.5 3.5 4.5)')
       WHERE event_map_version_id=v_emv_1 AND path_segment_id=9900241811;
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := false;
      RAISE EXCEPTION 'TASK5_CASE29A_EXPECTED_REJECTION' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM='TASK5_CASE29A_EXPECTED_REJECTION' THEN
          v_pass := false;
        ELSE
          RAISE;
        END IF;
      WHEN check_violation THEN
        GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
        IF position('transition linework must be ordered' in lower(v_error))>0 THEN
          v_pass := true;
        ELSE
          RAISE EXCEPTION 'CASE 29A failed for an unexpected approval reason: %',v_error;
        END IF;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 29A PASS: approval rechecked transition geometry changed after association';
    ELSE
      RAISE EXCEPTION 'CASE 29A FAIL: changed transition geometry was approved or rejected for the wrong reason';
    END IF;

    -- Case 29B: reassign the only segment from transition A to B. B becomes
    -- geometrically valid, but A is left without its required transition segment.
    -- Deferred validation must inspect both OLD and NEW parent identities.
    v_pass := false;
    BEGIN
      INSERT INTO design.path_connector(
          path_connector_id,path_id,event_map_id,event_map_version_id,
          map_component_identity_id,name,geometry,navigation_level_id
      ) VALUES
        (9900241820,9900241301,v_event_map_id,v_emv_1,9900241260,
         'Case 29B shared start',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 2)'),9900241101),
        (9900241821,9900241301,v_event_map_id,v_emv_1,9900241261,
         'Case 29B intermediate landing',ST_GeomFromEWKT('SRID=0;POINT Z(2.5 2.5 3)'),9900241102);
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES
        (9900241802,9900241503,'Case 29B source ramp',v_event_map_id,v_emv_1,
         9900241252,9900241101,9900241102,true,true,9900241820,9900241821,0.05),
        (9900241803,9900241503,'Case 29B destination ramp',v_event_map_id,v_emv_1,
         9900241253,9900241101,9900241102,true,true,9900241820,9900241530,0.05);
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
          event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241812,9900241301,81,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,2.5 2.5 3)'),v_event_map_id,v_emv_1,9900241254),
        (9900241813,9900241301,82,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.5 2.5 3,3 3 4)'),v_event_map_id,v_emv_1,9900241255);
      INSERT INTO design.ramp_path_segment(
          event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
      ) VALUES
        (v_event_map_id,v_emv_1,9900241802,9900241812,1),
        (v_event_map_id,v_emv_1,9900241803,9900241813,2);
      UPDATE design.ramp_path_segment
         SET ramp_id=9900241803,sequence_no=1
       WHERE event_map_version_id=v_emv_1 AND ramp_id=9900241802
         AND path_segment_id=9900241812;
      SET CONSTRAINTS design.ramp_transition_geometry_deferred,
                      design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 29B FAIL: source transition with no segments was not rejected';
    EXCEPTION
      WHEN check_violation THEN
        GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
        IF position('requires at least one associated transition path segment' in lower(v_error))>0 THEN
          v_pass := true;
        ELSE
          RAISE EXCEPTION 'CASE 29B failed for an unexpected reason: %',v_error;
        END IF;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 29B PASS: deferred reassignment rejected an empty OLD/source transition parent';
    ELSE
      RAISE EXCEPTION 'CASE 29B FAIL: reassignment left the source transition incomplete';
    END IF;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred,
                    design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- Case 29C: valid reassignment. A retains one valid segment; B receives
    -- the moved segment as its first segment and retains its own second segment.
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241822,9900241301,v_event_map_id,v_emv_1,9900241262,
       'Case 29C shared landing',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 2)'),9900241102),
      (9900241823,9900241301,v_event_map_id,v_emv_1,9900241263,
       'Case 29C first transition end',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),9900241102),
      (9900241824,9900241301,v_event_map_id,v_emv_1,9900241264,
       'Case 29C second transition end',ST_GeomFromEWKT('SRID=0;POINT Z(4 4 0)'),9900241101);
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES
      (9900241804,9900241503,'Case 29C retained source ramp',v_event_map_id,v_emv_1,
       9900241256,9900241101,9900241102,true,true,9900241303,9900241823,0.05),
      (9900241805,9900241503,'Case 29C destination ramp',v_event_map_id,v_emv_1,
       9900241257,9900241102,9900241101,true,true,9900241822,9900241824,0.05);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
        event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241814,9900241301,84,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241258),
      (9900241815,9900241301,85,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241259),
      (9900241816,9900241301,86,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(3 3 4,4 4 0)'),v_event_map_id,v_emv_1,9900241265);
    INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES
      (v_event_map_id,v_emv_1,9900241804,9900241814,1),
      (v_event_map_id,v_emv_1,9900241804,9900241815,2),
      (v_event_map_id,v_emv_1,9900241805,9900241816,2);
    UPDATE design.ramp SET to_path_connector_id=9900241822
     WHERE event_map_version_id=v_emv_1 AND ramp_id=9900241804;
    UPDATE design.ramp_path_segment SET ramp_id=9900241805,sequence_no=1
     WHERE event_map_version_id=v_emv_1 AND ramp_id=9900241804
       AND path_segment_id=9900241815;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred,
                    design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 29C PASS: reassignment succeeded with both OLD/source and NEW/destination transitions valid';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred,
                    design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- Case 30: an elevator has two stops on connectors whose level membership
    -- is enforced by elevator_stop_connector_level_fk, plus a directed edge.
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241830,9900241301,v_event_map_id,v_emv_1,9900241269,
       'Case 30 ground elevator stop',ST_GeomFromEWKT('SRID=0;POINT Z(5 5 0)'),9900241101),
      (9900241831,9900241301,v_event_map_id,v_emv_1,9900241270,
       'Case 30 upper elevator stop',ST_GeomFromEWKT('SRID=0;POINT Z(5 5 4)'),9900241102);
    INSERT INTO design.elevator(
        elevator_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241840,9900241503,'Case 30 level-matched elevator',
        v_event_map_id,v_emv_1,9900241268
    );
    INSERT INTO design.elevator_stop(
        elevator_stop_id,event_map_id,event_map_version_id,elevator_id,
        navigation_level_id,path_connector_id,stop_sequence
    ) VALUES
      (9900241850,v_event_map_id,v_emv_1,9900241840,9900241101,9900241830,1),
      (9900241851,v_event_map_id,v_emv_1,9900241840,9900241102,9900241831,2);
    INSERT INTO design.elevator_stop_connection(
        event_map_id,event_map_version_id,elevator_id,from_stop_id,to_stop_id,
        allow_from_to,allow_to_from
    ) VALUES (
        v_event_map_id,v_emv_1,9900241840,9900241850,9900241851,true,false
    );
    IF NOT EXISTS (
        SELECT 1 FROM design.elevator_stop es
        JOIN design.path_connector pc
          ON pc.event_map_version_id=es.event_map_version_id
         AND pc.path_connector_id=es.path_connector_id
         AND pc.navigation_level_id=es.navigation_level_id
        WHERE es.event_map_version_id=v_emv_1 AND es.elevator_id=9900241840
        GROUP BY es.elevator_id
        HAVING count(*)=2
    ) OR NOT EXISTS (
        SELECT 1 FROM design.elevator_stop_connection
         WHERE event_map_version_id=v_emv_1 AND elevator_id=9900241840
           AND from_stop_id=9900241850 AND to_stop_id=9900241851
           AND allow_from_to=true AND allow_to_from=false
    ) THEN
      RAISE EXCEPTION 'CASE 30 FAIL: level-matched elevator stops or directed connection were not retained';
    END IF;
    RAISE NOTICE 'CASE 30 PASS: elevator stops use level-matched connectors and directed stop connection is preserved';

    -- Approval verifies that the elevator has at least two stops and one
    -- directed connection, in addition to the composite connector-level FKs.
    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE30_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 30 PASS: Event Map Version approval accepted the level-matched elevator stops and directed connection';
    ELSE
      RAISE EXCEPTION 'CASE 30 FAIL: valid elevator stop configuration was not approved';
    END IF;

    -- Case 31: directly consecutive transitions share the exact connector
    -- identity and level. The approval test is isolated in a subtransaction.
    v_pass := false;
    BEGIN
      INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
      ) VALUES
        (9900241901,9900241503,'Case 31 first ramp',v_event_map_id,v_emv_1,
         9900241271,9900241101,9900241102,true,true,9900241303,9900241702,0.05),
        (9900241902,9900241503,'Case 31 second ramp',v_event_map_id,v_emv_1,
         9900241272,9900241102,9900241101,true,true,9900241702,9900241703,0.05);
      INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
        event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241911,9900241301,90,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241273),
        (9900241912,9900241301,91,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241274);
      INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
      ) VALUES
        (v_event_map_id,v_emv_1,9900241901,9900241911,1),
        (v_event_map_id,v_emv_1,9900241902,9900241912,1);
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE31_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 31 PASS: directly consecutive transitions sharing the exact connector identity and level were approved';
    ELSE
      RAISE EXCEPTION 'CASE 31 FAIL: valid direct transition hand-off was not approved';
    END IF;

    -- Case 32: coincident connector geometry is insufficient when the
    -- connector identities differ. Approval must reject the direct hand-off.
    v_pass := false;
    BEGIN
      INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
      ) VALUES
        (9900241903,9900241503,'Case 32 first ramp',v_event_map_id,v_emv_1,
         9900241275,9900241101,9900241102,true,true,9900241303,9900241702,0.05),
        (9900241904,9900241503,'Case 32 second ramp',v_event_map_id,v_emv_1,
         9900241276,9900241102,9900241101,true,true,9900241704,9900241703,0.05);
      INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
        event_map_version_id,map_component_identity_id
      ) VALUES
        (9900241913,9900241301,100,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241277),
        (9900241914,9900241301,101,'NORMAL',
         ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241278);
      INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
      ) VALUES
        (v_event_map_id,v_emv_1,9900241903,9900241913,1),
        (v_event_map_id,v_emv_1,9900241904,9900241914,1);
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      BEGIN
        UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
        RAISE EXCEPTION 'CASE 32 FAIL: approval accepted coincident but different connector identities';
      EXCEPTION WHEN check_violation THEN
        IF SQLERRM NOT LIKE '%directly consecutive transitions must share the exact connecting landing connector%' THEN
          RAISE;
        END IF;
        v_pass := true;
      END;
      RAISE EXCEPTION 'TASK5_CASE32_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM='TASK5_CASE32_ROLLBACK' THEN NULL; ELSE RAISE; END IF;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 32 PASS: approval rejected directly consecutive transitions with different connector IDs despite coincident geometry';
    ELSE
      RAISE EXCEPTION 'CASE 32 FAIL: different connector identities were not rejected';
    END IF;

    -- Case 33: a shared connector ID with a mismatched declared source level
    -- is rejected immediately by the composite landing foreign key.
    v_pass := false;
    BEGIN
      INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
      ) VALUES (
        9900241905,9900241503,'Case 33 first ramp',v_event_map_id,v_emv_1,
        9900241279,9900241101,9900241102,true,true,9900241303,9900241702,0.05
      );
      INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
      ) VALUES (
        9900241906,9900241503,'Case 33 mismatched next ramp',v_event_map_id,v_emv_1,
        9900241280,9900241101,9900241102,true,true,9900241702,9900241703,0.05
      );
      RAISE EXCEPTION 'CASE 33 FAIL: ramp accepted a shared connector with a mismatched declared source level';
    EXCEPTION WHEN foreign_key_violation THEN
      v_pass := true;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 33 PASS: shared connector with mismatched next-transition source level was rejected by the composite landing FK';
    ELSE
      RAISE EXCEPTION 'CASE 33 FAIL: mismatched connector level was not rejected';
    END IF;

    -- Additional fixture identities for Cases 34–36.
    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900241290,v_event_map_id,'RAMP'),
      (9900241291,v_event_map_id,'RAMP'),
      (9900241292,v_event_map_id,'PATH_SEGMENT'),
      (9900241293,v_event_map_id,'PATH_SEGMENT'),
      (9900241294,v_event_map_id,'PATH_SEGMENT'),
      (9900241295,v_event_map_id,'PATH_CONNECTOR'),
      (9900241296,v_event_map_id,'PATH_CONNECTOR'),
      (9900241297,v_event_map_id,'PATH_CONNECTOR'),
      (9900241298,v_event_map_id,'RAMP'),
      (9900241299,v_event_map_id,'PATH_SEGMENT'),
      (9900241300,v_event_map_id,'PATH'),
      (9900241301,v_event_map_id,'PATH_CONNECTOR'),
      (9900241302,v_event_map_id,'PATH_CONNECTOR'),
      (9900241303,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241304,v_event_map_id,'RAMP'),
      (9900241305,v_event_map_id,'PATH_SEGMENT'),
      (9900241306,v_event_map_id,'PATH_SEGMENT'),
      (9900241307,v_event_map_id,'RAMP'),
      (9900241308,v_event_map_id,'PATH_SEGMENT'),
      (9900241309,v_event_map_id,'PATH_CONNECTOR'),
      (9900241310,v_event_map_id,'PATH_CONNECTOR'),
      (9900241311,v_event_map_id,'PATH_CONNECTOR'),
      (9900241312,v_event_map_id,'PATH_CONNECTOR'),
      (9900241314,v_event_map_id,'PATH_SEGMENT'),
      (9900241315,v_event_map_id,'PATH_CONNECTOR'),
      (9900241316,v_event_map_id,'TRAVERSAL_PATH'),
      (9900241317,v_event_map_id,'PATH'),
      (9900241330,v_event_map_id,'STAIRCASE'),
      (9900241331,v_event_map_id,'FLIGHT'),
      (9900241332,v_event_map_id,'ESCALATOR'),
      (9900241333,v_event_map_id,'PATH_SEGMENT'),
      (9900241334,v_event_map_id,'PATH_SEGMENT'),
      (9900241335,v_event_map_id,'PATH_SEGMENT');

    -- Case 34: an ordinary, upper-level segment separates two transitions.
    -- The two transition ranges are therefore not directly consecutive; the
    -- ordinary segment's level must satisfy the first transition's TO and the
    -- second transition's FROM level.
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241940,9900241301,v_event_map_id,v_emv_1,9900241295,
       'Case 34 first ordinary interface',ST_GeomFromEWKT('SRID=0;POINT Z(4 4 4)'),9900241102),
      (9900241941,9900241301,v_event_map_id,v_emv_1,9900241296,
       'Case 34 second ordinary interface',ST_GeomFromEWKT('SRID=0;POINT Z(5 5 4)'),9900241102),
      (9900241942,9900241301,v_event_map_id,v_emv_1,9900241297,
       'Case 34 final ground landing',ST_GeomFromEWKT('SRID=0;POINT Z(8 8 0)'),9900241101);

    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES
      (9900241920,9900241503,'Case 34 first ramp',v_event_map_id,v_emv_1,
       9900241290,9900241101,9900241102,true,true,9900241303,9900241940,0.05),
      (9900241921,9900241503,'Case 34 second ramp',v_event_map_id,v_emv_1,
       9900241291,9900241102,9900241101,true,true,9900241941,9900241942,0.05);

    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241930,9900241301,110,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,4 4 4)'),NULL,v_event_map_id,v_emv_1,9900241292),
      (9900241931,9900241301,111,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(4 4 4,5 5 4)'),9900241102,v_event_map_id,v_emv_1,9900241293),
      (9900241932,9900241301,112,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(5 5 4,8 8 0)'),NULL,v_event_map_id,v_emv_1,9900241294);
    INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES
      (v_event_map_id,v_emv_1,9900241920,9900241930,1),
      (v_event_map_id,v_emv_1,9900241921,9900241932,1);

    IF NOT EXISTS (
      SELECT 1 FROM design.path_segment ps
       WHERE ps.path_segment_id=9900241931
         AND ps.navigation_level_id=9900241102
         AND ST_3DDistance(ST_StartPoint(ps.geometry),(SELECT geometry FROM design.path_connector WHERE path_connector_id=9900241940))<=0.05
         AND ST_3DDistance(ST_EndPoint(ps.geometry),(SELECT geometry FROM design.path_connector WHERE path_connector_id=9900241941))<=0.05
    ) THEN
      RAISE EXCEPTION 'CASE 34 FIXTURE FAIL: ordinary segment does not connect the two upper-level transition interfaces';
    END IF;

    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE34_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 34 PASS: ordinary upper-level path segment separates transitions and satisfies both level interfaces; direct hand-off rule does not apply';
    ELSE
      RAISE EXCEPTION 'CASE 34 FAIL: valid ordinary segment between transitions was not approved';
    END IF;

    -- Case 35: two individually valid transitions lie on different authored
    -- paths. Their connector IDs and landing levels differ; the direct
    -- transition-to-transition rule must not compare them across paths.
    INSERT INTO design.path(
        path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241304,v_event_id,'Case 35 independent transition path',v_event_map_id,v_emv_1,9900241300
    );
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241943,9900241304,v_event_map_id,v_emv_1,9900241301,
       'Case 35 second path start',ST_GeomFromEWKT('SRID=0;POINT Z(10 10 0)'),9900241101),
      (9900241944,9900241304,v_event_map_id,v_emv_1,9900241302,
       'Case 35 second path upper landing',ST_GeomFromEWKT('SRID=0;POINT Z(12 12 4)'),9900241102),
      (9900241945,9900241301,v_event_map_id,v_emv_1,9900241315,
       'Case 35 first path upper landing',ST_GeomFromEWKT('SRID=0;POINT Z(10 10 4)'),9900241102);

    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241950,'Case 35 second-path traversal',9900241943,9900241502,
        v_event_map_id,v_emv_1,9900241303
    );
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES
      (9900241922,9900241503,'Case 35 first-path ramp',v_event_map_id,v_emv_1,
       9900241298,9900241101,9900241102,true,true,9900241303,9900241945,0.05),
      (9900241923,9900241950,'Case 35 second-path ramp',v_event_map_id,v_emv_1,
       9900241304,9900241101,9900241102,true,true,9900241943,9900241944,0.05);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,
        event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241933,9900241301,120,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,10 10 4)'),v_event_map_id,v_emv_1,9900241299),
      (9900241934,9900241304,1,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(10 10 0,12 12 4)'),v_event_map_id,v_emv_1,9900241305);
    INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES
      (v_event_map_id,v_emv_1,9900241922,9900241933,1),
      (v_event_map_id,v_emv_1,9900241923,9900241934,1);

    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE35_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 35 PASS: transitions on different paths were validated independently and were not treated as a direct hand-off';
    ELSE
      RAISE EXCEPTION 'CASE 35 FAIL: transitions on separate paths were incorrectly treated as a direct hand-off or failed individual validation';
    END IF;

    -- Case 36 uses its own path so it is isolated from the independent Case 34/35
    -- fixtures above.
    INSERT INTO design.path(
        path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (9900241305,v_event_id,'Case 36 approach-ramp-bridge path',v_event_map_id,v_emv_1,9900241317);

    -- Case 36: database fixture for an ordinary approach, internal ramp and
    -- ordinary bridge continuation. Assert the 3D interfaces and destination
    -- alignment explicitly, then test DB Event Map Version approval. End-to-end
    -- Studio API reachability remains an integration-test responsibility.
    INSERT INTO design.path_connector(
        path_connector_id,path_id,event_map_id,event_map_version_id,
        map_component_identity_id,name,geometry,navigation_level_id
    ) VALUES
      (9900241947,9900241305,v_event_map_id,v_emv_1,9900241309,
       'Case 36 route start',ST_GeomFromEWKT('SRID=0;POINT Z(0 0 0)'),9900241101),
      (9900241948,9900241305,v_event_map_id,v_emv_1,9900241310,
       'Case 36 ramp from landing',ST_GeomFromEWKT('SRID=0;POINT Z(1 1 0)'),9900241101),
      (9900241949,9900241305,v_event_map_id,v_emv_1,9900241311,
       'Case 36 ramp to landing',ST_GeomFromEWKT('SRID=0;POINT Z(2 2 4)'),9900241102),
      (9900241951,9900241305,v_event_map_id,v_emv_1,9900241312,
       'Case 36 traversal destination connector',ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)'),9900241102);
    INSERT INTO design.traversal_path(
        traversal_path_id,name,path_connector_id,traversal_destination_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241952,'Case 36 approach-ramp-bridge traversal',9900241947,9900241502,
        v_event_map_id,v_emv_1,9900241316
    );
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (
        9900241924,9900241952,'Case 36 internal ramp',v_event_map_id,v_emv_1,
        9900241307,9900241101,9900241102,true,true,9900241948,9900241949,0.05
    );
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241935,9900241305,130,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(0 0 0,1 1 0)'),9900241101,v_event_map_id,v_emv_1,9900241306),
      (9900241936,9900241305,131,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 4)'),NULL,v_event_map_id,v_emv_1,9900241308),
      (9900241937,9900241305,132,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 4,3 3 4)'),9900241102,v_event_map_id,v_emv_1,9900241314);
    INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_emv_1,9900241924,9900241936,1);

    IF NOT EXISTS (
      SELECT 1
        FROM design.path_segment approach
        JOIN design.path_segment bridge ON bridge.path_segment_id=9900241937
        JOIN design.path_connector route_start ON route_start.path_connector_id=9900241947
        JOIN design.path_connector ramp_from ON ramp_from.path_connector_id=9900241948
        JOIN design.path_connector ramp_to ON ramp_to.path_connector_id=9900241949
        JOIN design.path_connector destination_connector ON destination_connector.path_connector_id=9900241951
        JOIN design.poi destination_poi ON destination_poi.poi_id=9900241520
       WHERE approach.path_segment_id=9900241935
         AND ST_3DDistance(ST_StartPoint(approach.geometry),route_start.geometry)<=0.05
         AND ST_3DDistance(ST_EndPoint(approach.geometry),ramp_from.geometry)<=0.05
         AND ST_3DDistance(ST_StartPoint(bridge.geometry),ramp_to.geometry)<=0.05
         AND ST_3DDistance(ST_EndPoint(bridge.geometry),destination_connector.geometry)<=0.05
         AND ST_3DDistance(destination_connector.geometry,destination_poi.geometry)<=0.05
         AND approach.navigation_level_id=9900241101
         AND bridge.navigation_level_id=9900241102
    ) THEN
      RAISE EXCEPTION 'CASE 36 FIXTURE FAIL: approach/ramp/bridge 3D interfaces or destination alignment are incomplete';
    END IF;

    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE36_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE NOTICE 'CASE 36 DB PASS: ordinary approach, internal ramp and ordinary bridge continuation satisfy DB approval and explicit 3D interface checks';
      RAISE NOTICE 'CASE 36 API REACHABILITY: NOT TESTED by this SQL harness; requires Studio API integration test';
    ELSE
      RAISE EXCEPTION 'CASE 36 FAIL: valid approach-ramp-bridge database fixture was not approved';
    END IF;

    -- Cases 37–44: crossing geometry is checked on write and revalidated at approval.
    -- Version 1 fixture: exact A/B endpoints on GROUND.
    INSERT INTO design.path(path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241306,v_event_id,'Case 37–39 crossing path',v_event_map_id,v_emv_1,9900241318);
    INSERT INTO design.junction(
        junction_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id,
        geometry,navigation_level_id
    ) VALUES
      (9900241960,v_event_id,'Case 37–39 crossing A',v_event_map_id,v_emv_1,9900241320,
       ST_GeomFromEWKT('SRID=0;POINT Z(0 0 0)'),9900241101),
      (9900241961,v_event_id,'Case 37–39 crossing B',v_event_map_id,v_emv_1,9900241321,
       ST_GeomFromEWKT('SRID=0;POINT Z(10 0 0)'),9900241101);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,event_map_id,event_map_version_id,
        map_component_identity_id,geometry,navigation_level_id
    ) VALUES (
      9900241964,9900241306,1,'NORMAL',v_event_map_id,v_emv_1,9900241319,
      ST_GeomFromEWKT('SRID=0;LINESTRING Z(0 0 0,10 0 0)'),9900241101
    );
    INSERT INTO design.crossing(
        crossing_id,event_id,event_map_id,event_map_version_id,map_component_identity_id,
        path_segment_id,junction_a_id,junction_b_id,crossing_type,endpoint_tolerance_m,
        direction_a_to_b_allowed,direction_b_to_a_allowed,description
    ) VALUES (
      9900241966,v_event_id,v_event_map_id,v_emv_1,9900241322,
      9900241964,9900241960,9900241961,'PEDESTRIAN',0.05,true,true,'Task 5 synthetic crossing'
    );
    UPDATE design.crossing SET description='Case 37 endpoint revalidation on UPDATE'
     WHERE event_map_version_id=v_emv_1 AND crossing_id=9900241966;
    RAISE NOTICE 'CASE 37 PASS: valid crossing INSERT and UPDATE retained matching path-segment A/B endpoints';

    -- Case 38: mutate a referenced junction without touching crossing; approval must recheck.
    UPDATE design.junction
       SET geometry=ST_GeomFromEWKT('SRID=0;POINT Z(10.25 0 0)')
     WHERE event_map_version_id=v_emv_1 AND junction_id=9900241961;
    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE38_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE EXCEPTION 'CASE 38 FAIL: approval accepted a crossing after referenced junction geometry moved beyond tolerance';
    END IF;
    RAISE NOTICE 'CASE 38 PASS: approval rejected changed referenced junction geometry although crossing row was untouched';

    -- Case 39: restore within tolerance and approve the version.
    UPDATE design.junction
       SET geometry=ST_GeomFromEWKT('SRID=0;POINT Z(10.02 0 0)')
     WHERE event_map_version_id=v_emv_1 AND junction_id=9900241961;
    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_1;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_1;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE39_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF NOT v_pass THEN
      RAISE EXCEPTION 'CASE 39 FAIL: approval rejected restored crossing geometry within tolerance';
    END IF;
    RAISE NOTICE 'CASE 39 PASS: crossing geometry restored within tolerance and Event Map Version approval succeeded';

    -- Case 40: a valid crossing becomes invalid when B is moved to another level.
    INSERT INTO design.path(path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241307,v_event_id,'Case 40 crossing path',v_event_map_id,v_emv_2,9900241323);
    INSERT INTO design.junction(
        junction_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id,
        geometry,navigation_level_id
    ) VALUES
      (9900241962,v_event_id,'Case 40 crossing A',v_event_map_id,v_emv_2,9900241325,
       ST_GeomFromEWKT('SRID=0;POINT Z(20 0 0)'),9900241103),
      (9900241963,v_event_id,'Case 40 crossing B',v_event_map_id,v_emv_2,9900241326,
       ST_GeomFromEWKT('SRID=0;POINT Z(30 0 0)'),9900241103);
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,event_map_id,event_map_version_id,
        map_component_identity_id,geometry,navigation_level_id
    ) VALUES (
      9900241965,9900241307,1,'NORMAL',v_event_map_id,v_emv_2,9900241324,
      ST_GeomFromEWKT('SRID=0;LINESTRING Z(20 0 0,30 0 0)'),9900241103
    );
    INSERT INTO design.crossing(
        crossing_id,event_id,event_map_id,event_map_version_id,map_component_identity_id,
        path_segment_id,junction_a_id,junction_b_id,crossing_type,endpoint_tolerance_m,
        direction_a_to_b_allowed,direction_b_to_a_allowed,description
    ) VALUES (
      9900241967,v_event_id,v_event_map_id,v_emv_2,9900241327,
      9900241965,9900241962,9900241963,'PEDESTRIAN',0.05,true,true,'Task 5 synthetic crossing level test'
    );
    UPDATE design.junction SET navigation_level_id=9900241104
     WHERE event_map_version_id=v_emv_2 AND junction_id=9900241963;
    v_pass := false;
    BEGIN
      UPDATE design.event_map_version SET status='IN_REVIEW' WHERE event_map_version_id=v_emv_2;
      UPDATE design.event_map_version SET status='APPROVED' WHERE event_map_version_id=v_emv_2;
      v_pass := true;
      RAISE EXCEPTION 'TASK5_CASE40_ROLLBACK' USING ERRCODE='P0001';
    EXCEPTION
      WHEN SQLSTATE 'P0001' THEN NULL;
      WHEN check_violation THEN v_pass := false;
    END;
    IF v_pass THEN
      RAISE EXCEPTION 'CASE 40 FAIL: approval accepted crossing whose B junction changed navigation level';
    END IF;
    RAISE NOTICE 'CASE 40 PASS: approval rejected crossing after referenced B junction changed navigation level';


    -- Cases 41–44: transition exclusivity and ordinary/transition exclusivity.
    -- Reuse the valid Case 36 ramp and its transition segment where appropriate.
    -- The two new transition parents share the same valid traversal route.
    INSERT INTO design.staircase(
        staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241993,9900241952,'Cases 41–42 exclusivity staircase',v_event_map_id,v_emv_1,9900241330
    );
    INSERT INTO design.flight(
        flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
        9900241991,9900241993,1,'Cases 41–42 exclusivity flight',v_event_map_id,v_emv_1,
        9900241331,9900241101,9900241102,true,true,9900241948,9900241949,0.05
    );
    INSERT INTO design.escalator(
        escalator_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (
        9900241992,9900241952,'Cases 41–42 exclusivity escalator',v_event_map_id,v_emv_1,
        9900241332,9900241102,9900241101,true,true,9900241949,9900241948,0.05
    );

    -- Give both transition parents their own valid segment before testing
    -- conflicting claims. This is required because the deferred transition
    -- validator rejects a parent with no associated segment at COMMIT.
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241939,9900241305,133,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 4)'),NULL,
       v_event_map_id,v_emv_1,9900241334),
      (9900241943,9900241305,134,'NORMAL',
       ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 4,1 1 0)'),NULL,
       v_event_map_id,v_emv_1,9900241335);
    INSERT INTO design.flight_path_segment(
        event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_emv_1,9900241991,9900241939,1);
    INSERT INTO design.escalator_path_segment(
        event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_emv_1,9900241992,9900241943,1);

    -- Case 41: Case 36's path segment already has a RAMP claim. A FLIGHT claim
    -- for that same versioned segment must be rejected immediately.
    v_pass := false;
    BEGIN
      INSERT INTO design.flight_path_segment(
          event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
      ) VALUES (v_event_map_id,v_emv_1,9900241991,9900241936,1);
      RAISE EXCEPTION 'CASE 41 EXPECTED EXCLUSIVITY REJECTION NOT RAISED' USING ERRCODE='P0001';
    EXCEPTION
      WHEN unique_violation THEN v_pass := true;
      WHEN SQLSTATE 'P0001' THEN RAISE;
    END;
    IF NOT v_pass THEN
      RAISE EXCEPTION 'CASE 41 FAIL: one path segment accepted both RAMP and FLIGHT membership';
    END IF;
    RAISE NOTICE 'CASE 41 PASS: a path segment already assigned to a ramp rejected a subsequent flight assignment';

    -- Case 42: use a separate unclaimed segment on the same route. The FLIGHT
    -- claim succeeds first; a competing ESCALATOR claim must then fail.
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,event_map_id,event_map_version_id,
        map_component_identity_id,geometry,navigation_level_id
    ) VALUES (
        9900241938,9900241305,129,'NORMAL',v_event_map_id,v_emv_1,9900241333,
        ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 4)'),NULL
    );
    v_pass := false;
    BEGIN
      INSERT INTO design.flight_path_segment(
          event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no
      ) VALUES (v_event_map_id,v_emv_1,9900241991,9900241938,1);
      INSERT INTO design.escalator_path_segment(
          event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no
      ) VALUES (v_event_map_id,v_emv_1,9900241992,9900241938,1);
      RAISE EXCEPTION 'CASE 42 EXPECTED EXCLUSIVITY REJECTION NOT RAISED' USING ERRCODE='P0001';
    EXCEPTION
      WHEN unique_violation THEN v_pass := true;
      WHEN SQLSTATE 'P0001' THEN RAISE;
    END;
    IF NOT v_pass THEN
      RAISE EXCEPTION 'CASE 42 FAIL: one path segment accepted both FLIGHT and ESCALATOR membership';
    END IF;
    RAISE NOTICE 'CASE 42 PASS: a path segment assigned to a flight rejected a subsequent escalator assignment';

    -- Case 43: a transition-assigned segment cannot also acquire an ordinary
    -- navigation-level claim. The BEFORE navigation-level guard rejects the update.
    v_pass := false;
    BEGIN
      UPDATE design.path_segment SET navigation_level_id=9900241101
       WHERE event_map_version_id=v_emv_1 AND path_segment_id=9900241936;
      RAISE EXCEPTION 'CASE 43 EXPECTED EXCLUSIVITY REJECTION NOT RAISED' USING ERRCODE='P0001';
    EXCEPTION
      WHEN check_violation THEN v_pass := true;
      WHEN unique_violation THEN v_pass := true;
      WHEN SQLSTATE 'P0001' THEN RAISE;
    END;
    IF NOT v_pass THEN
      RAISE EXCEPTION 'CASE 43 FAIL: a transition-assigned segment accepted a navigation_level_id';
    END IF;
    RAISE NOTICE 'CASE 43 PASS: setting navigation_level_id on a ramp-assigned path segment was rejected';

    -- Case 44: an ordinary segment already has its ORDINARY ledger claim;
    -- assigning it to a ramp must be rejected by transition exclusivity.
    v_pass := false;
    BEGIN
      INSERT INTO design.ramp_path_segment(
          event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
      ) VALUES (v_event_map_id,v_emv_1,9900241924,9900241935,2);
      RAISE EXCEPTION 'CASE 44 EXPECTED EXCLUSIVITY REJECTION NOT RAISED' USING ERRCODE='P0001';
    EXCEPTION
      WHEN check_violation THEN v_pass := true;
      WHEN unique_violation THEN v_pass := true;
      WHEN SQLSTATE 'P0001' THEN RAISE;
    END;
    IF NOT v_pass THEN
      RAISE EXCEPTION 'CASE 44 FAIL: an ordinary path segment accepted transition assignment';
    END IF;
    RAISE NOTICE 'CASE 44 PASS: a path segment with ordinary navigation-level membership rejected ramp assignment';

    -- Case 45 concurrency fixture. The path, connectors, traversal path and
    -- unclaimed transition candidate are committed now. Session A will create
    -- the ramp and transition claim while Session B races an ordinary claim.
    IF EXISTS (SELECT 1 FROM design.map_component_identity WHERE map_component_identity_id BETWEEN 9900243001 AND 9900243006)
       OR EXISTS (SELECT 1 FROM design.path WHERE path_id=9900243301)
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id IN (9900243401,9900243402))
       OR EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id=9900243501)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id=9900243601)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id=9900243701) THEN
      RAISE EXCEPTION 'Case 45 fixture ID collision; no Case 45 fixture inserted';
    END IF;

    INSERT INTO design.map_component_identity(map_component_identity_id,event_map_id,component_type)
    VALUES
      (9900243001,v_event_map_id,'PATH'),
      (9900243002,v_event_map_id,'PATH_CONNECTOR'),
      (9900243003,v_event_map_id,'PATH_CONNECTOR'),
      (9900243004,v_event_map_id,'TRAVERSAL_PATH'),
      (9900243005,v_event_map_id,'RAMP'),
      (9900243006,v_event_map_id,'PATH_SEGMENT');

    INSERT INTO design.path(path_id,event_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900243301,v_event_id,'Case 45 concurrent membership path',v_event_map_id,v_emv_1,9900243001);

    INSERT INTO design.path_connector(
      path_connector_id,path_id,event_map_id,event_map_version_id,map_component_identity_id,
      name,geometry,navigation_level_id
    ) VALUES
      (9900243401,9900243301,v_event_map_id,v_emv_1,9900243002,
       'Case 45 ramp from',ST_GeomFromEWKT('SRID=0;POINT Z(20 20 0)'),9900241101),
      (9900243402,9900243301,v_event_map_id,v_emv_1,9900243003,
       'Case 45 ramp to',ST_GeomFromEWKT('SRID=0;POINT Z(22 22 4)'),9900241102);

    INSERT INTO design.traversal_path(
      traversal_path_id,name,path_connector_id,traversal_destination_id,
      event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
      9900243501,'Case 45 concurrent membership traversal',9900243401,9900241502,
      v_event_map_id,v_emv_1,9900243004
    );

    INSERT INTO design.path_segment(
      path_segment_id,path_id,sequence_no,segment_type,geometry,navigation_level_id,
      event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
      9900243601,9900243301,1,'NORMAL',
      ST_GeomFromEWKT('SRID=0;LINESTRING Z(20 20 0,22 22 4)'),NULL,
      v_event_map_id,v_emv_1,9900243006
    );
    RAISE NOTICE 'CASE 45 FIXTURE READY: path segment 9900243601 has no ordinary or transition membership claim';

END;
$task5_cases_37_44$;

COMMIT;
