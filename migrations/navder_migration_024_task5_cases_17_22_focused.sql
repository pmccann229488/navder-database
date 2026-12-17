-- Navder Studio — Migration 024 Task 5
-- Focused behavioural tests: cases 17–22 only
-- Target: navder_migration_test (PostgreSQL 18.6)
-- Synthetic fixture only; all changes are rolled back.
-- Requires the post-Migration 024 schema represented by the supplied schema dump.
-- Run with: psql -X -v ON_ERROR_STOP=1 -d navder_migration_test -f navder_migration_024_task5_cases_17_22_focused.sql

\set ON_ERROR_STOP on

BEGIN;

DO $task5_cases_17_22$
DECLARE
    v_event_id bigint := 9900240001;
    v_base_map_id bigint := 9900240002;
    v_base_map_version_id bigint := 9900240003;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_now timestamptz := clock_timestamp();
    v_payload bytea := convert_to('NAVDER_TASK5_CASES_17_22_SYNTHETIC_FIXTURE_ONLY', 'UTF8');
    v_hash text;
    v_count integer;
    v_poi_type_id bigint;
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
       OR EXISTS (SELECT 1 FROM design.path WHERE path_id=9900241301)
       OR EXISTS (SELECT 1 FROM design.path_connector WHERE path_connector_id IN (9900241303,9900241530))
       OR EXISTS (SELECT 1 FROM design.poi WHERE poi_id=9900241520)
       OR EXISTS (SELECT 1 FROM design.poi_type WHERE poi_type_id=9900241590)
       OR EXISTS (SELECT 1 FROM design.traversal_destination WHERE traversal_destination_id=9900241502)
       OR EXISTS (SELECT 1 FROM design.traversal_path WHERE traversal_path_id=9900241503)
       OR EXISTS (SELECT 1 FROM design.ramp WHERE ramp_id BETWEEN 9900241600 AND 9900241612)
       OR EXISTS (SELECT 1 FROM design.staircase WHERE staircase_id=9900241607)
       OR EXISTS (SELECT 1 FROM design.flight WHERE flight_id=9900241608)
       OR EXISTS (SELECT 1 FROM design.escalator WHERE escalator_id=9900241610)
       OR EXISTS (SELECT 1 FROM design.path_segment WHERE path_segment_id BETWEEN 9900241620 AND 9900241637) THEN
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


    -- Shared path segment fixture: all transition segments are ENU 3D and
    -- intentionally have NULL navigation_level_id; ordinary interleaving
    -- segments have an explicit level.

    -- CASE 17A: association sequence has a gap (1,3).
    BEGIN
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241600,9900241503,'Case 17A association sequence gap',v_event_map_id,v_emv_1,
              9900241070,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES
      (9900241620,9900241301,9,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241071),
      (9900241621,9900241301,10,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241072);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241600,9900241620,1),
           (v_event_map_id,v_emv_1,9900241600,9900241621,3);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 17A FAIL: association sequence gap was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 17A PASS: association sequence gap was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 17B: association sequence starts at 2 instead of 1.
    BEGIN
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241603,9900241503,'Case 17B association sequence starts at 2',v_event_map_id,v_emv_1,
              9900241073,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241622,9900241301,11,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),v_event_map_id,v_emv_1,9900241074);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241603,9900241622,2);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 17B FAIL: association sequence starting at 2 was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 17B PASS: association sequence not starting at 1 was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 18: physical design.path sequence values 4 and 5 are valid even
    -- though the transition association sequence is 1 and 2.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241605,9900241503,'Case 18 non-one physical range',v_event_map_id,v_emv_1,
              9900241075,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES
      (9900241623,9900241301,4,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241076),
      (9900241624,9900241301,5,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241077);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241605,9900241623,1),
           (v_event_map_id,v_emv_1,9900241605,9900241624,2);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 18 PASS: ramp transition accepted physical path sequence values 4 and 5 with association sequence 1 and 2';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 19: an ordinary segment at physical sequence 2 interleaves ramp
    -- transition segments at 1 and 3; deferred validation must reject.
    BEGIN
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241606,9900241503,'Case 19 ramp interleaved physical range',v_event_map_id,v_emv_1,
              9900241078,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id,navigation_level_id)
    VALUES
      (9900241625,9900241301,1,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241079,NULL),
      (9900241626,9900241301,2,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,2.5 2.5 3)'),v_event_map_id,v_emv_1,9900241081,9900241101),
      (9900241627,9900241301,3,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.5 2.5 3,3 3 4)'),v_event_map_id,v_emv_1,9900241080,NULL);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241606,9900241625,1),
           (v_event_map_id,v_emv_1,9900241606,9900241627,2);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 19 FAIL: interleaved ordinary path segment was accepted within ramp range';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 19 PASS: ramp transition with ordinary path segment interleaved was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 20: repeat the interleaved physical path range rejection for a
    -- staircase flight.
    BEGIN
    INSERT INTO design.staircase(staircase_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES (9900241607,9900241503,'Case 20 test staircase',v_event_map_id,v_emv_1,9900241082);
    INSERT INTO design.flight(
        flight_id,staircase_id,sequence_no,name,event_map_id,event_map_version_id,map_component_identity_id,
        from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
        from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (9900241608,9900241607,1,'Case 20 interleaved flight',v_event_map_id,v_emv_1,9900241083,
              9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id,navigation_level_id)
    VALUES
      (9900241628,9900241301,9,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241084,NULL),
      (9900241629,9900241301,10,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,2.5 2.5 3)'),v_event_map_id,v_emv_1,9900241086,9900241101),
      (9900241630,9900241301,11,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.5 2.5 3,3 3 4)'),v_event_map_id,v_emv_1,9900241085,NULL);
    INSERT INTO design.flight_path_segment(event_map_id,event_map_version_id,flight_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241608,9900241628,1),
           (v_event_map_id,v_emv_1,9900241608,9900241630,2);
      SET CONSTRAINTS design.flight_transition_geometry_deferred, design.flight_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 20 FAIL: interleaved ordinary path segment was accepted within flight range';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 20 PASS: staircase flight with ordinary path segment interleaved was rejected';
    END;
    SET CONSTRAINTS design.flight_transition_geometry_deferred, design.flight_transition_segments_geometry_deferred DEFERRED;

    -- CASE 21: repeat the interleaved physical path range rejection for an
    -- escalator transition.
    BEGIN
    INSERT INTO design.escalator(
        escalator_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id,
        from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
        from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
    ) VALUES (9900241610,9900241503,'Case 21 interleaved escalator',v_event_map_id,v_emv_1,9900241087,
              9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id,navigation_level_id)
    VALUES
      (9900241631,9900241301,12,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241088,NULL),
      (9900241632,9900241301,13,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,2.5 2.5 3)'),v_event_map_id,v_emv_1,9900241090,9900241101),
      (9900241633,9900241301,14,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.5 2.5 3,3 3 4)'),v_event_map_id,v_emv_1,9900241089,NULL);
    INSERT INTO design.escalator_path_segment(event_map_id,event_map_version_id,escalator_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241610,9900241631,1),
           (v_event_map_id,v_emv_1,9900241610,9900241633,2);
      SET CONSTRAINTS design.escalator_transition_geometry_deferred, design.escalator_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 21 FAIL: interleaved ordinary path segment was accepted within escalator range';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 21 PASS: escalator with ordinary path segment interleaved was rejected';
    END;
    SET CONSTRAINTS design.escalator_transition_geometry_deferred, design.escalator_transition_segments_geometry_deferred DEFERRED;

    -- CASE 22A: contiguous association sequence 1,2 follows physical path
    -- order 15,16 and is accepted.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241611,9900241503,'Case 22A correctly ordered ramp',v_event_map_id,v_emv_1,
              9900241091,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES
      (9900241634,9900241301,15,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241092),
      (9900241635,9900241301,16,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241093);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241611,9900241634,1),
           (v_event_map_id,v_emv_1,9900241611,9900241635,2);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 22 PASS: contiguous association sequence follows ascending physical path sequence';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 22B: reverse the association-to-physical ordering while keeping
    -- association sequence values contiguous; validator must reject.
    BEGIN
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (9900241612,9900241503,'Case 22B reversed physical ordering',v_event_map_id,v_emv_1,
              9900241094,9900241101,9900241102,true,true,9900241303,9900241530,0.05);
    INSERT INTO design.path_segment(path_segment_id,path_id,sequence_no,segment_type,geometry,event_map_id,event_map_version_id,map_component_identity_id)
    VALUES
      (9900241636,9900241301,17,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241095),
      (9900241637,9900241301,18,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241096);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES (v_event_map_id,v_emv_1,9900241612,9900241637,1),
           (v_event_map_id,v_emv_1,9900241612,9900241636,2);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 22 FAIL: reversed association-to-physical ordering was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 22 PASS: contiguous association sequence with reversed physical path order was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

END;
$task5_cases_17_22$;

ROLLBACK;
