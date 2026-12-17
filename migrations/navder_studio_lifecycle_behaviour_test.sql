-- Navder Studio lifecycle / immutability behavioural test
-- Run ONLY against navder_migration_test.
-- All test rows are rolled back at the end. Sequence values may advance.
-- Requires migrations 017-021 and PostGIS.

\set ON_ERROR_STOP on
BEGIN;

DO $test$
DECLARE
    v_event_id bigint;
    v_base_map_id bigint;
    v_base_map_version_id bigint;
    v_event_map_id bigint;
    v_version_1_id bigint;
    v_version_2_id bigint;
    v_junction_identity_id bigint;
    v_junction_1_id bigint;
    v_junction_2_id bigint;
    v_path_identity_id bigint;
    v_path_segment_identity_id bigint;
    v_path_id bigint;
    v_path_segment_id bigint;
    v_activated_at timestamptz;
    v_blocked boolean;
BEGIN
    RAISE NOTICE 'TEST 1: create event, Base Map and Base Map Version';

    INSERT INTO design.event (
        name, status, start_at, end_at
    ) VALUES (
        'Studio lifecycle test event', 'DRAFT',
        now() + interval '30 days', now() + interval '32 days'
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO design.base_map (name, description)
    VALUES ('Studio lifecycle test Base Map', 'Temporary behavioural test')
    RETURNING base_map_id INTO v_base_map_id;

    INSERT INTO design.base_map_version (
        base_map_id, version_number, name, vertical_datum,
        vertical_unit, coordinate_origin, local_coordinate_system,
        local_to_geographic_transform
    ) VALUES (
        v_base_map_id, 1, 'Test survey v1', 'Test vertical datum',
        'metre', ST_SetSRID(ST_MakePoint(-7.0, 55.0, 0.0), 4326),
        'Test local ENU frame', '{"type":"test-identity-transform"}'::jsonb
    ) RETURNING base_map_version_id INTO v_base_map_version_id;

    UPDATE design.base_map_version
       SET status = 'APPROVED'
     WHERE base_map_version_id = v_base_map_version_id;

    IF (SELECT status FROM design.base_map_version
         WHERE base_map_version_id = v_base_map_version_id) <> 'APPROVED' THEN
        RAISE EXCEPTION 'Base Map Version did not reach APPROVED';
    END IF;

    RAISE NOTICE 'PASS: Base Map Version can be approved when coordinate metadata is complete';

    -- An approved Base Map Version must be immutable.
    v_blocked := false;
    BEGIN
        UPDATE design.base_map_version
           SET notes = 'This edit must be rejected'
         WHERE base_map_version_id = v_base_map_version_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: approved Base Map Version accepted an edit';
    END IF;
    RAISE NOTICE 'PASS: approved Base Map Version is immutable';

    RAISE NOTICE 'TEST 2: create Event Map and first Draft version';

    INSERT INTO design.event_map (event_id, base_map_id, name)
    VALUES (v_event_id, v_base_map_id, 'Studio lifecycle test Event Map')
    RETURNING event_map_id INTO v_event_map_id;

    -- Exactly one Event Map is allowed per Event.
    v_blocked := false;
    BEGIN
        INSERT INTO design.event_map (event_id, base_map_id, name)
        VALUES (v_event_id, v_base_map_id, 'Duplicate Event Map');
    EXCEPTION WHEN unique_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: duplicate Event Map was accepted for one Event';
    END IF;
    RAISE NOTICE 'PASS: one Event Map per Event is enforced';

    INSERT INTO design.event_map_version (
        event_map_id, base_map_id, base_map_version_id,
        version_number, name, change_summary
    ) VALUES (
        v_event_map_id, v_base_map_id, v_base_map_version_id,
        1, 'Test map version 1', 'Initial test snapshot'
    ) RETURNING event_map_version_id INTO v_version_1_id;

    INSERT INTO design.map_component_identity (event_map_id, component_type)
    VALUES (v_event_map_id, 'JUNCTION')
    RETURNING map_component_identity_id INTO v_junction_identity_id;

    INSERT INTO design.junction (
        event_id, name, geometry, event_map_id,
        event_map_version_id, map_component_identity_id
    ) VALUES (
        v_event_id, 'Test junction v1', ST_SetSRID(ST_MakePoint(-7.0, 55.0), 4326),
        v_event_map_id, v_version_1_id, v_junction_identity_id
    ) RETURNING junction_id INTO v_junction_1_id;

    -- Create a path and segment to test same-version relationship integrity.
    INSERT INTO design.map_component_identity (event_map_id, component_type)
    VALUES (v_event_map_id, 'PATH')
    RETURNING map_component_identity_id INTO v_path_identity_id;

    INSERT INTO design.path (
        event_id, name, event_map_id, event_map_version_id,
        map_component_identity_id
    ) VALUES (
        v_event_id, 'Test path v1', v_event_map_id, v_version_1_id,
        v_path_identity_id
    ) RETURNING path_id INTO v_path_id;

    INSERT INTO design.map_component_identity (event_map_id, component_type)
    VALUES (v_event_map_id, 'PATH_SEGMENT')
    RETURNING map_component_identity_id INTO v_path_segment_identity_id;

    INSERT INTO design.path_segment (
        path_id, sequence_no, geometry, width_metres,
        event_map_id, event_map_version_id, map_component_identity_id
    ) VALUES (
        v_path_id, 1,
        ST_SetSRID(ST_MakeLine(
            ST_MakePoint(-7.0, 55.0), ST_MakePoint(-7.0001, 55.0001)
        ), 4326),
        4.00, v_event_map_id, v_version_1_id, v_path_segment_identity_id
    ) RETURNING path_segment_id INTO v_path_segment_id;

    UPDATE design.junction
       SET name = 'Test junction v1 edited while Draft'
     WHERE junction_id = v_junction_1_id;

    UPDATE design.event_map_version
       SET change_summary = 'Draft edit accepted'
     WHERE event_map_version_id = v_version_1_id;

    RAISE NOTICE 'PASS: Draft Event Map Version and its content are editable';

    RAISE NOTICE 'TEST 3: submission locks authored content';

    UPDATE design.event_map_version
       SET status = 'IN_REVIEW'
     WHERE event_map_version_id = v_version_1_id;

    IF (SELECT submitted_at FROM design.event_map_version
         WHERE event_map_version_id = v_version_1_id) IS NULL THEN
        RAISE EXCEPTION 'FAIL: submitted_at was not set automatically';
    END IF;

    v_blocked := false;
    BEGIN
        UPDATE design.junction SET name = 'Forbidden review edit'
         WHERE junction_id = v_junction_1_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: content edit was accepted while IN_REVIEW';
    END IF;

    v_blocked := false;
    BEGIN
        DELETE FROM design.path_segment WHERE path_segment_id = v_path_segment_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: content deletion was accepted while IN_REVIEW';
    END IF;
    RAISE NOTICE 'PASS: submission timestamp set; review content is locked against update/delete';

    RAISE NOTICE 'TEST 4: approval and publication lifecycle';

    UPDATE design.event_map_version
       SET status = 'APPROVED'
     WHERE event_map_version_id = v_version_1_id;

    IF (SELECT approved_at FROM design.event_map_version
         WHERE event_map_version_id = v_version_1_id) IS NULL THEN
        RAISE EXCEPTION 'FAIL: approved_at was not set automatically';
    END IF;

    UPDATE design.event_map_version
       SET status = 'PUBLISHED'
     WHERE event_map_version_id = v_version_1_id;

    IF (SELECT published_at FROM design.event_map_version
         WHERE event_map_version_id = v_version_1_id) IS NULL THEN
        RAISE EXCEPTION 'FAIL: published_at was not set automatically';
    END IF;

    -- Activation pointer selects only a PUBLISHED version; timestamp is automatic.
    UPDATE design.event_map
       SET active_event_map_version_id = v_version_1_id
     WHERE event_map_id = v_event_map_id;

    SELECT activated_at INTO v_activated_at
      FROM design.event_map WHERE event_map_id = v_event_map_id;
    IF v_activated_at IS NULL THEN
        RAISE EXCEPTION 'FAIL: activation timestamp was not set';
    END IF;

    -- Direct timestamp tampering must be ignored by the trigger.
    UPDATE design.event_map
       SET activated_at = '2000-01-01 00:00:00+00'
     WHERE event_map_id = v_event_map_id;
    IF (SELECT activated_at FROM design.event_map
         WHERE event_map_id = v_event_map_id) IS DISTINCT FROM v_activated_at THEN
        RAISE EXCEPTION 'FAIL: activated_at could be changed independently';
    END IF;

    RAISE NOTICE 'PASS: approval/publication timestamps and activation timestamp are controlled';

    -- Published content cannot be edited or deleted.
    v_blocked := false;
    BEGIN
        UPDATE design.junction SET name = 'Forbidden published edit'
         WHERE junction_id = v_junction_1_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: published content edit was accepted';
    END IF;

    v_blocked := false;
    BEGIN
        DELETE FROM design.event_map_version
         WHERE event_map_version_id = v_version_1_id;
    EXCEPTION WHEN restrict_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: Event Map Version deletion was accepted';
    END IF;

    v_blocked := false;
    BEGIN
        UPDATE design.event_map_version SET status = 'ARCHIVED'
         WHERE event_map_version_id = v_version_1_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: active published version was archived';
    END IF;
    RAISE NOTICE 'PASS: published content/version retained; active version cannot be archived';

    RAISE NOTICE 'TEST 5: second version, stable identity and cross-version protection';

    INSERT INTO design.event_map_version (
        event_map_id, base_map_id, base_map_version_id,
        version_number, name, change_summary
    ) VALUES (
        v_event_map_id, v_base_map_id, v_base_map_version_id,
        2, 'Test map version 2', 'Second test snapshot'
    ) RETURNING event_map_version_id INTO v_version_2_id;

    -- Same logical junction reuses the stable identity but gets a new physical row ID.
    INSERT INTO design.junction (
        event_id, name, geometry, event_map_id,
        event_map_version_id, map_component_identity_id
    ) VALUES (
        v_event_id, 'Test junction v2', ST_SetSRID(ST_MakePoint(-7.0002, 55.0002), 4326),
        v_event_map_id, v_version_2_id, v_junction_identity_id
    ) RETURNING junction_id INTO v_junction_2_id;

    IF v_junction_1_id = v_junction_2_id THEN
        RAISE EXCEPTION 'FAIL: component primary key was reused across versions';
    END IF;

    -- A v2 path segment must not point to a v1 path.
    v_blocked := false;
    BEGIN
        INSERT INTO design.path_segment (
            path_id, sequence_no, geometry, width_metres,
            event_map_id, event_map_version_id, map_component_identity_id
        ) VALUES (
            v_path_id, 99,
            ST_SetSRID(ST_MakeLine(
                ST_MakePoint(-7.0, 55.0), ST_MakePoint(-7.0002, 55.0002)
            ), 4326),
            4.00, v_event_map_id, v_version_2_id,
            (SELECT map_component_identity_id
               FROM design.map_component_identity
              WHERE event_map_id = v_event_map_id
                AND component_type = 'PATH_SEGMENT'
              ORDER BY map_component_identity_id DESC LIMIT 1)
        );
    EXCEPTION WHEN foreign_key_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: cross-version path-segment relationship was accepted';
    END IF;

    -- Complete v2 lifecycle and switch the active pointer.
    UPDATE design.event_map_version SET status = 'IN_REVIEW'
     WHERE event_map_version_id = v_version_2_id;
    UPDATE design.event_map_version SET status = 'APPROVED'
     WHERE event_map_version_id = v_version_2_id;
    UPDATE design.event_map_version SET status = 'PUBLISHED'
     WHERE event_map_version_id = v_version_2_id;
    UPDATE design.event_map SET active_event_map_version_id = v_version_2_id
     WHERE event_map_id = v_event_map_id;

    -- Once v1 is no longer active, it may be archived; its data remains retained.
    UPDATE design.event_map_version SET status = 'ARCHIVED'
     WHERE event_map_version_id = v_version_1_id;

    IF (SELECT status FROM design.event_map_version
         WHERE event_map_version_id = v_version_1_id) <> 'ARCHIVED' THEN
        RAISE EXCEPTION 'FAIL: inactive published v1 could not be archived';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM design.junction WHERE junction_id = v_junction_1_id) THEN
        RAISE EXCEPTION 'FAIL: historical v1 component row was not retained';
    END IF;
    IF (SELECT active_event_map_version_id FROM design.event_map
         WHERE event_map_id = v_event_map_id) <> v_version_2_id THEN
        RAISE EXCEPTION 'FAIL: active Event Map Version pointer did not switch to v2';
    END IF;

    RAISE NOTICE 'PASS: v2 has distinct component rows, reuses stable identity, cross-version link rejected';
    RAISE NOTICE 'PASS: v1 archived only after deactivation; historical component row retained';

    -- Stable identity keys/types/ownership cannot be rewritten or deleted.
    v_blocked := false;
    BEGIN
        UPDATE design.map_component_identity
           SET stable_key = gen_random_uuid()
         WHERE map_component_identity_id = v_junction_identity_id;
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;
    IF NOT v_blocked THEN
        RAISE EXCEPTION 'FAIL: stable component identity key was mutable';
    END IF;

    RAISE NOTICE 'PASS: stable component identity key is immutable';
    RAISE NOTICE 'ALL BEHAVIOURAL TESTS PASSED';
END;
$test$;

ROLLBACK;

\echo 'Test transaction rolled back. No test records were retained.'
