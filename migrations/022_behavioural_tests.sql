
-- Navder Migration 022 — transactional behavioural tests
-- Target: navder_migration_test ONLY.
-- All test data is rolled back.
-- Requires Migration 022 to have been applied successfully.

\set ON_ERROR_STOP on

BEGIN;

DO $tests$
DECLARE
    cat bigint;
    a1 bigint;
    a2 bigint;
    u1 uuid;
    r2 bigint;

    test_event_id bigint;
    test_base_map_id bigint;
    test_base_map_version_id bigint;
    test_event_map_id bigint;
    draft_version_id bigint;
    review_version_id bigint;
    draft_identity_id bigint;
    review_identity_id bigint;
    test_poi_type_id bigint;
    draft_poi_id bigint;
    review_poi_id bigint;

    test_poi_type_code text;
BEGIN
    ----------------------------------------------------------------
    -- 1. Safety preflight
    ----------------------------------------------------------------

    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION
            'Tests restricted to navder_migration_test; current database is %',
            current_database();
    END IF;

    IF to_regclass('design.asset') IS NULL
       OR to_regclass('design.asset_category') IS NULL
       OR to_regclass('design.asset_representation') IS NULL
       OR to_regclass('design.poi') IS NULL THEN
        RAISE EXCEPTION
            'Migration 022 tables are missing. Apply Migration 022 first.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'design'
          AND table_name = 'poi'
          AND column_name = 'asset_id'
    ) THEN
        RAISE EXCEPTION 'design.poi.asset_id is missing';
    END IF;

    RAISE NOTICE 'PASS: database and Migration 022 preflight';

    ----------------------------------------------------------------
    -- 2. Asset identity tests
    ----------------------------------------------------------------

    SELECT asset_category_id
      INTO STRICT cat
      FROM design.asset_category
     WHERE code = 'VEHICLE';

    INSERT INTO design.asset (
        asset_code,
        name,
        asset_category_id
    )
    VALUES (
        '__M022_TEST_A__',
        'Migration 022 test asset A',
        cat
    )
    RETURNING asset_id, asset_uuid
         INTO a1, u1;

    INSERT INTO design.asset (
        asset_code,
        name,
        asset_category_id
    )
    VALUES (
        '__M022_TEST_B__',
        'Migration 022 test asset B',
        cat
    )
    RETURNING asset_id INTO a2;

    IF a1 IS NULL OR u1 IS NULL OR a2 IS NULL THEN
        RAISE EXCEPTION 'Generated asset identity test failed';
    END IF;

    BEGIN
        INSERT INTO design.asset (
            asset_code,
            name,
            asset_category_id
        )
        VALUES ('__M022_TEST_A__', 'Duplicate code', cat);

        RAISE EXCEPTION 'Duplicate asset_code unexpectedly accepted';
    EXCEPTION
        WHEN unique_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO design.asset (
            asset_uuid,
            asset_code,
            name,
            asset_category_id
        )
        VALUES (
            u1,
            '__M022_DUP_UUID__',
            'Duplicate UUID',
            cat
        );

        RAISE EXCEPTION 'Duplicate asset_uuid unexpectedly accepted';
    EXCEPTION
        WHEN unique_violation THEN NULL;
    END;

    BEGIN
        UPDATE design.asset
           SET asset_code = '__M022_CHANGED__'
         WHERE asset_id = a1;

        RAISE EXCEPTION 'Asset code unexpectedly mutable';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        DELETE FROM design.asset
         WHERE asset_id = a1;

        RAISE EXCEPTION 'Asset deletion unexpectedly accepted';
    EXCEPTION
        WHEN restrict_violation THEN NULL;
    END;

    BEGIN
        UPDATE design.asset
           SET status = 'UNKNOWN'
         WHERE asset_id = a1;

        RAISE EXCEPTION 'Invalid asset status unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO design.asset (
            asset_code,
            name,
            asset_category_id
        )
        VALUES (
            '__M022_BAD_CATEGORY__',
            'Invalid category',
            -999999
        );

        RAISE EXCEPTION 'Invalid asset category unexpectedly accepted';
    EXCEPTION
        WHEN foreign_key_violation THEN NULL;
    END;

    RAISE NOTICE 'PASS: asset creation, generated identities and constraints';

    ----------------------------------------------------------------
    -- 3. Representation tests
    ----------------------------------------------------------------

    INSERT INTO design.asset_representation (
        asset_id,
        platform,
        representation_key,
        uri,
        revision,
        checksum
    )
    VALUES (
        a1,
        'BLENDER',
        'blender.test.v1',
        's3://test/a.blend',
        1,
        repeat('a', 64)
    );

    INSERT INTO design.asset_representation (
        asset_id,
        platform,
        representation_key,
        uri,
        revision,
        checksum
    )
    VALUES (
        a1,
        'UNITY',
        'unity.test.v1',
        's3://test/a1.prefab',
        1,
        repeat('a', 64)
    );

    INSERT INTO design.asset_representation (
        asset_id,
        platform,
        representation_key,
        uri,
        revision,
        checksum,
        status
    )
    VALUES (
        a1,
        'UNITY',
        'unity.test.v2',
        's3://test/a2.prefab',
        2,
        repeat('b', 64),
        'CURRENT'
    )
    RETURNING asset_representation_id INTO r2;

    IF (
        SELECT status
          FROM design.asset_representation
         WHERE asset_id = a1
           AND platform = 'UNITY'
           AND revision = 1
    ) <> 'SUPERSEDED' THEN
        RAISE EXCEPTION 'Revision 1 was not superseded';
    END IF;

    IF (
        SELECT count(*)
          FROM design.asset_representation
         WHERE asset_id = a1
           AND platform = 'UNITY'
           AND status = 'CURRENT'
    ) <> 1 THEN
        RAISE EXCEPTION
            'Expected exactly one CURRENT Unity representation';
    END IF;

    BEGIN
        INSERT INTO design.asset_representation (
            asset_id,
            platform,
            representation_key,
            uri,
            revision,
            checksum
        )
        VALUES (
            a1,
            'UNITY',
            'unity.test.old',
            's3://test/old',
            1,
            repeat('a', 64)
        );

        RAISE EXCEPTION 'Non-increasing revision unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO design.asset_representation (
            asset_id,
            platform,
            representation_key,
            uri,
            revision,
            checksum
        )
        VALUES (
            a1,
            'UNREAL',
            'unreal.test',
            's3://test/unreal',
            3,
            repeat('a', 64)
        );

        RAISE EXCEPTION 'Invalid platform unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO design.asset_representation (
            asset_id,
            platform,
            representation_key,
            uri,
            revision,
            checksum
        )
        VALUES (
            a1,
            'UNITY',
            'unity.bad.checksum',
            's3://test/bad',
            3,
            'bad'
        );

        RAISE EXCEPTION 'Invalid checksum unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        UPDATE design.asset_representation
           SET uri = 's3://changed'
         WHERE asset_representation_id = r2;

        RAISE EXCEPTION 'Representation URI unexpectedly mutable';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    BEGIN
        UPDATE design.asset_representation
           SET status = 'CURRENT'
         WHERE asset_id = a1
           AND platform = 'UNITY'
           AND revision = 1;

        RAISE EXCEPTION 'SUPERSEDED -> CURRENT unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    UPDATE design.asset_representation
       SET status = 'RETIRED'
     WHERE asset_representation_id = r2;

    BEGIN
        UPDATE design.asset_representation
           SET status = 'CURRENT'
         WHERE asset_representation_id = r2;

        RAISE EXCEPTION 'RETIRED -> CURRENT unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    RAISE NOTICE 'PASS: representation revisions, uniqueness and lifecycle';

    ----------------------------------------------------------------
    -- 4. Create self-contained Event Map and POI test fixtures
    ----------------------------------------------------------------

    -- Create an event.
    INSERT INTO design.event (
        name,
        start_at,
        end_at
    )
    VALUES (
        '__M022_TEST_EVENT__',
        now(),
        now() + interval '1 day'
    )
    RETURNING event_id INTO test_event_id;

    -- Create a Navder-owned Base Map.
    INSERT INTO design.base_map (
        name,
        description
    )
    VALUES (
        '__M022_TEST_BASE_MAP__',
        'Temporary Migration 022 behavioural test fixture'
    )
    RETURNING base_map_id INTO test_base_map_id;

    -- Create its first survey version.
    INSERT INTO design.base_map_version (
        base_map_id,
        version_number,
        name,
        vertical_datum
    )
    VALUES (
        test_base_map_id,
        1,
        '__M022_TEST_BASE_MAP_VERSION__',
        'Test vertical datum'
    )
    RETURNING base_map_version_id INTO test_base_map_version_id;

    -- Create the event-specific map.
    INSERT INTO design.event_map (
        event_id,
        base_map_id,
        name
    )
    VALUES (
        test_event_id,
        test_base_map_id,
        '__M022_TEST_EVENT_MAP__'
    )
    RETURNING event_map_id INTO test_event_map_id;

    -- Create the first DRAFT Event Map Version.
    INSERT INTO design.event_map_version (
        event_map_id,
        base_map_id,
        base_map_version_id,
        version_number,
        name
    )
    VALUES (
        test_event_map_id,
        test_base_map_id,
        test_base_map_version_id,
        1,
        '__M022_TEST_DRAFT_VERSION__'
    )
    RETURNING event_map_version_id INTO draft_version_id;

    -- Create a second DRAFT version. This will later move to IN_REVIEW.
    INSERT INTO design.event_map_version (
        event_map_id,
        base_map_id,
        base_map_version_id,
        version_number,
        name
    )
    VALUES (
        test_event_map_id,
        test_base_map_id,
        test_base_map_version_id,
        2,
        '__M022_TEST_REVIEW_VERSION__'
    )
    RETURNING event_map_version_id INTO review_version_id;

    -- Create the stable logical POI identities.
    INSERT INTO design.map_component_identity (
        event_map_id,
        component_type
    )
    VALUES (
        test_event_map_id,
        'POI'
    )
    RETURNING map_component_identity_id INTO draft_identity_id;

    INSERT INTO design.map_component_identity (
        event_map_id,
        component_type
    )
    VALUES (
        test_event_map_id,
        'POI'
    )
    RETURNING map_component_identity_id INTO review_identity_id;

    -- Create a dedicated POI type for these tests.
    test_poi_type_code :=
        '__M022_TEST_POI_' ||
        substr(gen_random_uuid()::text, 1, 8);

    INSERT INTO design.poi_type (
        code,
        name,
        description
    )
    VALUES (
        test_poi_type_code,
        'Migration 022 test POI',
        'Temporary POI type for transactional behavioural tests'
    )
    RETURNING poi_type_id INTO test_poi_type_id;

    -- Create a POI in the first DRAFT version with no asset.
    INSERT INTO design.poi (
        event_id,
        name,
        poi_type_id,
        description,
        geometry,
        event_map_id,
        event_map_version_id,
        map_component_identity_id
    )
    VALUES (
        test_event_id,
        '__M022_TEST_DRAFT_POI__',
        test_poi_type_id,
        'Temporary DRAFT POI fixture',
        public.ST_SetSRID(
            public.ST_MakePoint(-7.3, 55.0),
            4326
        ),
        test_event_map_id,
        draft_version_id,
        draft_identity_id
    )
    RETURNING poi_id INTO draft_poi_id;

    -- Create another POI in the second DRAFT version.
    -- Its version will subsequently move to IN_REVIEW.
    INSERT INTO design.poi (
        event_id,
        name,
        poi_type_id,
        description,
        geometry,
        event_map_id,
        event_map_version_id,
        map_component_identity_id
    )
    VALUES (
        test_event_id,
        '__M022_TEST_REVIEW_POI__',
        test_poi_type_id,
        'Temporary POI for non-DRAFT guard test',
        public.ST_SetSRID(
            public.ST_MakePoint(-7.31, 55.01),
            4326
        ),
        test_event_map_id,
        review_version_id,
        review_identity_id
    )
    RETURNING poi_id INTO review_poi_id;

    IF draft_poi_id IS NULL OR review_poi_id IS NULL THEN
        RAISE EXCEPTION 'POI fixture creation failed';
    END IF;

    RAISE NOTICE 'PASS: self-contained Event Map and POI fixtures created';

    ----------------------------------------------------------------
    -- 5. DRAFT POI asset association tests
    ----------------------------------------------------------------

    -- New POI has no asset association.
    IF NOT EXISTS (
        SELECT 1
          FROM design.poi
         WHERE poi_id = draft_poi_id
           AND asset_id IS NULL
    ) THEN
        RAISE EXCEPTION 'New POI should initially have asset_id NULL';
    END IF;

    -- Assign an existing asset.
    UPDATE design.poi
       SET asset_id = a1
     WHERE poi_id = draft_poi_id;

    IF NOT EXISTS (
        SELECT 1
          FROM design.poi
         WHERE poi_id = draft_poi_id
           AND asset_id = a1
    ) THEN
        RAISE EXCEPTION 'DRAFT POI asset assignment failed';
    END IF;

    -- Change the selected asset.
    UPDATE design.poi
       SET asset_id = a2
     WHERE poi_id = draft_poi_id;

    IF NOT EXISTS (
        SELECT 1
          FROM design.poi
         WHERE poi_id = draft_poi_id
           AND asset_id = a2
    ) THEN
        RAISE EXCEPTION 'DRAFT POI asset reassignment failed';
    END IF;

    -- Invalid asset FK must be rejected.
    BEGIN
        UPDATE design.poi
           SET asset_id = 9223372036854775000
         WHERE poi_id = draft_poi_id;

        RAISE EXCEPTION 'Invalid POI asset FK unexpectedly accepted';
    EXCEPTION
        WHEN foreign_key_violation THEN NULL;
    END;

    -- Retirement must not invalidate the historical POI reference.
    UPDATE design.asset
       SET status = 'RETIRED'
     WHERE asset_id = a2;

    IF NOT EXISTS (
        SELECT 1
          FROM design.poi
         WHERE poi_id = draft_poi_id
           AND asset_id = a2
    ) THEN
        RAISE EXCEPTION
            'Retiring an asset invalidated its historical POI reference';
    END IF;

    -- Deleting a referenced asset must be rejected.
    BEGIN
        DELETE FROM design.asset
         WHERE asset_id = a2;

        RAISE EXCEPTION 'Referenced asset deletion unexpectedly accepted';
    EXCEPTION
        WHEN foreign_key_violation OR restrict_violation THEN NULL;
    END;

    RAISE NOTICE 'PASS: DRAFT POI asset assignment, reassignment and FK protection';

    ----------------------------------------------------------------
    -- 6. Non-DRAFT POI content protection
    ----------------------------------------------------------------

    -- Move the second Event Map Version from DRAFT to IN_REVIEW.
    UPDATE design.event_map_version
       SET status = 'IN_REVIEW'
     WHERE event_map_id = test_event_map_id
       AND event_map_version_id = review_version_id;

    IF (
        SELECT status
          FROM design.event_map_version
         WHERE event_map_id = test_event_map_id
           AND event_map_version_id = review_version_id
    ) <> 'IN_REVIEW' THEN
        RAISE EXCEPTION 'Event Map Version did not enter IN_REVIEW';
    END IF;

    -- Changing asset_id on a POI in a non-DRAFT version must fail.
    BEGIN
        UPDATE design.poi
           SET asset_id = a1
         WHERE poi_id = review_poi_id;

        RAISE EXCEPTION
            'Non-DRAFT POI asset update unexpectedly accepted';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    -- Confirm the failed update left the original NULL association intact.
    IF NOT EXISTS (
        SELECT 1
          FROM design.poi
         WHERE poi_id = review_poi_id
           AND asset_id IS NULL
    ) THEN
        RAISE EXCEPTION
            'Non-DRAFT POI was modified despite lifecycle protection';
    END IF;

    RAISE NOTICE 'PASS: non-DRAFT POI asset changes are blocked';

    ----------------------------------------------------------------
    -- 7. Final test summary
    ----------------------------------------------------------------

    RAISE NOTICE 'SUCCESS: Migration 022 behavioural tests completed.';
    RAISE NOTICE 'All test fixtures and changes will be rolled back.';
END;
$tests$;

ROLLBACK;

