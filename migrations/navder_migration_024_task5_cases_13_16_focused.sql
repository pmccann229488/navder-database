-- Navder Studio — Migration 024 Task 5
-- Focused behavioural tests: cases 13–16 only
-- Target: navder_migration_test (PostgreSQL 18.6)
-- Synthetic fixture only; all changes are rolled back.
-- Requires the post-Migration 024 schema represented by the supplied schema dump.
-- Run with: psql -X -v ON_ERROR_STOP=1 -d navder_migration_test -f navder_migration_024_task5_cases_13_16_focused.sql

\set ON_ERROR_STOP on

BEGIN;

DO $task5_cases_13_16$
DECLARE
    v_event_id bigint := 9900240001;
    v_base_map_id bigint := 9900240002;
    v_base_map_version_id bigint := 9900240003;
    v_event_map_id bigint := 9900240004;
    v_emv_1 bigint := 9900240005;
    v_emv_2 bigint := 9900240006;
    v_now timestamptz := clock_timestamp();
    v_payload bytea := convert_to('NAVDER_TASK5_CASES_13_16_SYNTHETIC_FIXTURE_ONLY', 'UTF8');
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
      (9900241068,v_event_map_id,'PATH_SEGMENT');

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

    -- CASE 13: valid one-segment ramp; the physical path sequence is 4,
    -- demonstrating that the transition association sequence starts at 1
    -- independently of design.path.sequence_no.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (
        9900241570,9900241503,'Case 13 valid ramp',v_event_map_id,v_emv_1,
        9900241060,9900241101,9900241102,true,true,9900241303,9900241530,0.05
    );
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES (
        9900241571,9900241301,4,'NORMAL',
        ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3 3 4)'),
        v_event_map_id,v_emv_1,9900241061
    );
    INSERT INTO design.ramp_path_segment(
        event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
    ) VALUES (v_event_map_id,v_emv_1,9900241570,9900241571,1);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 13 PASS: valid ramp segment matches both independent landing connectors within 3D tolerance';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 14: first segment start is 0.20 m beyond tolerance.
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (
          9900241572,9900241503,'Case 14 invalid start',v_event_map_id,v_emv_1,
          9900241062,9900241101,9900241102,true,true,9900241303,9900241530,0.05
      );
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,
          event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES (
          9900241573,9900241301,5,'NORMAL',
          ST_GeomFromEWKT('SRID=0;LINESTRING Z(1.2 1 0,3 3 4)'),
          v_event_map_id,v_emv_1,9900241063
      );
      INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241572,9900241573,1);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 14 FAIL: start beyond endpoint tolerance was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 14 PASS: start beyond endpoint tolerance was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 15: final segment end is 0.20 m beyond tolerance.
    BEGIN
      INSERT INTO design.ramp(
          ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
          map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
          allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
          endpoint_tolerance_m
      ) VALUES (
          9900241574,9900241503,'Case 15 invalid end',v_event_map_id,v_emv_1,
          9900241064,9900241101,9900241102,true,true,9900241303,9900241530,0.05
      );
      INSERT INTO design.path_segment(
          path_segment_id,path_id,sequence_no,segment_type,geometry,
          event_map_id,event_map_version_id,map_component_identity_id
      ) VALUES (
          9900241575,9900241301,6,'NORMAL',
          ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,3.2 3 4)'),
          v_event_map_id,v_emv_1,9900241065
      );
      INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
      VALUES (v_event_map_id,v_emv_1,9900241574,9900241575,1);
      SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 15 FAIL: end beyond endpoint tolerance was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 15 PASS: end beyond endpoint tolerance was rejected';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    -- CASE 16: two consecutive transition segments; 3 cm gap passes a 5 cm
    -- tolerance, while a 10 cm gap fails the same parent validator.
    INSERT INTO design.ramp(
        ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,
        map_component_identity_id,from_navigation_level_id,to_navigation_level_id,
        allow_from_to,allow_to_from,from_path_connector_id,to_path_connector_id,
        endpoint_tolerance_m
    ) VALUES (
        9900241576,9900241503,'Case 16 two-segment ramp',v_event_map_id,v_emv_1,
        9900241066,9900241101,9900241102,true,true,9900241303,9900241530,0.05
    );
    INSERT INTO design.path_segment(
        path_segment_id,path_id,sequence_no,segment_type,geometry,
        event_map_id,event_map_version_id,map_component_identity_id
    ) VALUES
      (9900241577,9900241301,7,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(1 1 0,2 2 2)'),v_event_map_id,v_emv_1,9900241067),
      (9900241578,9900241301,8,'NORMAL',ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.03 2 2,3 3 4)'),v_event_map_id,v_emv_1,9900241068);
    INSERT INTO design.ramp_path_segment(event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no)
    VALUES
      (v_event_map_id,v_emv_1,9900241576,9900241577,1),
      (v_event_map_id,v_emv_1,9900241576,9900241578,2);
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred IMMEDIATE;
    RAISE NOTICE 'CASE 16 PASS: consecutive transition segments with 3D gap within tolerance were accepted';
    SET CONSTRAINTS design.ramp_transition_geometry_deferred, design.ramp_transition_segments_geometry_deferred DEFERRED;

    BEGIN
      UPDATE design.path_segment
         SET geometry=ST_GeomFromEWKT('SRID=0;LINESTRING Z(2.1 2 2,3 3 4)')
       WHERE event_map_version_id=v_emv_1 AND path_segment_id=9900241578;
      -- Geometry changes do not themselves fire the transition constraint
      -- trigger. Touch the parent so its deferred validation runs against the
      -- changed segment, exercising the actual database enforcement path.
      UPDATE design.ramp
         SET updated_at=clock_timestamp()
       WHERE event_map_version_id=v_emv_1 AND ramp_id=9900241576;
      SET CONSTRAINTS design.ramp_transition_geometry_deferred IMMEDIATE;
      RAISE EXCEPTION 'CASE 16 FAIL: 3D gap beyond endpoint tolerance was accepted';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'CASE 16 PASS: deferred ramp validation rejected consecutive transition segments with a 3D gap beyond tolerance';
    END;
    SET CONSTRAINTS design.ramp_transition_geometry_deferred DEFERRED;

END;
$task5_cases_13_16$;

ROLLBACK;
