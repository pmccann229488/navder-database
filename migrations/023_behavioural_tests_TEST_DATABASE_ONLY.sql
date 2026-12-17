-- Navder Migration 023 transactional behavioural tests.
-- TARGET: navder_migration_test ONLY. All fixtures are rolled back.
-- Requires Migration 022 and Migration 023, plus separately installed btree_gist.
\set ON_ERROR_STOP on

BEGIN;
DO $tests$
DECLARE
    cat_id bigint;
    customer_a bigint;
    customer_b bigint;
    standard_id bigint;
    bespoke_id bigint;
    uncommissioned_id bigint;
    standard_bundle_id text := '123456';
    standard_bundle_key text := 'large_burger_van';
    scan_code text;
    commission_grant_id bigint;
    unity_rep_v1 bigint;
    unity_rep_v2 bigint;
    test_event_id bigint;
    v_base_map_id bigint;
    v_base_map_version_id bigint;
    v_event_map_id bigint;
    v_event_map_version_id bigint;
    identity_a bigint;
    identity_b bigint;
    v_poi_type_id bigint;
    poi_a bigint;
    poi_b bigint;
    v_replacement_id bigint;
    saved_customer_id bigint;
    saved_grant_id bigint;
BEGIN
    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION 'Tests restricted to navder_migration_test; current database is %', current_database();
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='btree_gist') THEN
        RAISE EXCEPTION 'btree_gist prerequisite is missing.';
    END IF;

    RAISE NOTICE 'Starting Migration 023 behavioural tests.';

    IF position('pg_trigger_depth' IN pg_get_functiondef('design.guard_asset_scanning_code()'::regprocedure)) = 0 THEN
        RAISE EXCEPTION 'Scanning-code guard is not hardened to permit assignment only from the nested commissioning trigger.';
    END IF;

    -- Customers.
    INSERT INTO design.customer(legal_name, trading_name, country_code, email)
    VALUES ('__M023_CUSTOMER_A__','Burger Business A','GB','m023-a@example.invalid')
    RETURNING customer_id INTO customer_a;
    INSERT INTO design.customer(legal_name, trading_name, country_code, email)
    VALUES ('__M023_CUSTOMER_B__','Burger Business B','GB','m023-b@example.invalid')
    RETURNING customer_id INTO customer_b;

    -- Create an ordinary standard asset and a commissioned bespoke scan.
    SELECT asset_category_id INTO STRICT cat_id FROM design.asset_category WHERE code='VEHICLE';
    INSERT INTO design.asset(asset_code,name,asset_category_id)
    VALUES ('__M023_STANDARD_ASSET__','Large burger van standard',cat_id)
    RETURNING asset_id INTO standard_id;
    INSERT INTO design.standard_asset(asset_id,bundle_asset_id,bundle_key)
    VALUES (standard_id,standard_bundle_id,standard_bundle_key);

    -- A bespoke asset without a commission must not accept a caller-chosen code.
    INSERT INTO design.asset(asset_code,name,asset_category_id)
    VALUES ('__M023_UNCOMMISSIONED_ASSET__','Uncommissioned scan fixture',cat_id)
    RETURNING asset_id INTO uncommissioned_id;
    BEGIN
        UPDATE design.asset SET scanning_code='NV-999998' WHERE asset_id=uncommissioned_id;
        RAISE EXCEPTION 'Direct scanning-code assignment to an uncommissioned asset unexpectedly succeeded.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    INSERT INTO design.asset(asset_code,name,asset_category_id)
    VALUES ('__M023_BESPOKE_ASSET__','Branded burger van scan',cat_id)
    RETURNING asset_id INTO bespoke_id;
    INSERT INTO design.asset_commission(asset_id,customer_id,commission_reference)
    VALUES (bespoke_id,customer_a,'M023-COMMISSION-001');
    SELECT scanning_code INTO STRICT scan_code FROM design.asset WHERE asset_id=bespoke_id;
    IF scan_code !~ '^NV-[0-9]{6,}$' THEN RAISE EXCEPTION 'Scanning code was not generated correctly: %', scan_code; END IF;
    SELECT asset_access_grant_id INTO STRICT commission_grant_id
      FROM design.asset_access_grant WHERE asset_id=bespoke_id AND customer_id=customer_a AND status='ACTIVE';
    IF EXISTS (SELECT 1 FROM design.standard_asset WHERE asset_id=bespoke_id) THEN
        RAISE EXCEPTION 'Commissioned bespoke asset was also registered as standard.';
    END IF;

    -- Scanning code cannot be changed or cleared.
    BEGIN
        UPDATE design.asset SET scanning_code='NV-999999' WHERE asset_id=bespoke_id;
        RAISE EXCEPTION 'Scanning code mutation unexpectedly succeeded.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- A standard asset cannot be commissioned.
    BEGIN
        INSERT INTO design.asset_commission(asset_id,customer_id,commission_reference)
        VALUES (standard_id,customer_a,'M023-INVALID-STANDARD-COMMISSION');
        RAISE EXCEPTION 'Standard asset commissioning unexpectedly succeeded.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- Create the two platform representations for the bespoke scan.
    INSERT INTO design.asset_representation(asset_id,platform,representation_key,uri,revision,checksum)
    VALUES (bespoke_id,'UNITY','m023.unity.v1','https://assets.navder.invalid/m023/unity-v1',1,repeat('a',64))
    RETURNING asset_representation_id INTO unity_rep_v1;

    -- Create a complete minimal Event Map fixture. Base Map Version is approved
    -- at insertion so the existing approval guard remains authoritative.
    INSERT INTO design.event(name,start_at,end_at)
    VALUES ('__M023_EVENT__',now(),now()+interval '1 day')
    RETURNING event_id INTO test_event_id;
    INSERT INTO design.base_map(name,description)
    VALUES ('__M023_BASE_MAP__','Migration 023 behavioural fixture')
    RETURNING base_map_id INTO v_base_map_id;
    INSERT INTO design.base_map_version(
        base_map_id,version_number,name,status,vertical_datum,vertical_unit,
        coordinate_origin,local_coordinate_system,local_to_geographic_transform
    ) VALUES (
        v_base_map_id,1,'__M023_BASE_MAP_VERSION__','APPROVED','Ordnance Datum Newlyn','metre',
        public.ST_SetSRID(public.ST_MakePoint(-7.3,55.0,0.0),4326),
        'Navder ENU local frame','{"convention":"right-handed ENU"}'::jsonb
    ) RETURNING base_map_version_id INTO v_base_map_version_id;
    INSERT INTO design.event_map(event_id,base_map_id,name)
    VALUES (test_event_id,v_base_map_id,'__M023_EVENT_MAP__')
    RETURNING event_map_id INTO v_event_map_id;
    INSERT INTO design.event_map_version(event_map_id,base_map_id,base_map_version_id,version_number,name)
    VALUES (v_event_map_id,v_base_map_id,v_base_map_version_id,1,'__M023_EVENT_MAP_VERSION__')
    RETURNING event_map_version_id INTO v_event_map_version_id;

    INSERT INTO design.map_component_identity(event_map_id,component_type)
    VALUES (v_event_map_id,'POI') RETURNING map_component_identity_id INTO identity_a;
    INSERT INTO design.map_component_identity(event_map_id,component_type)
    VALUES (v_event_map_id,'POI') RETURNING map_component_identity_id INTO identity_b;
    INSERT INTO design.poi_type(code,name,description)
    VALUES ('__M023_POI_TYPE__','Migration 023 test POI','Temporary test type')
    RETURNING poi_type_id INTO v_poi_type_id;

    INSERT INTO design.poi(event_id,name,poi_type_id,description,geometry,asset_id,event_map_id,event_map_version_id,map_component_identity_id,elevation_m)
    VALUES (test_event_id,'Burger van POI A',v_poi_type_id,'First standard burger van POI',
            public.ST_SetSRID(public.ST_MakePoint(-7.3001,55.0001),4326),standard_id,v_event_map_id,v_event_map_version_id,identity_a,12.5)
    RETURNING poi_id INTO poi_a;
    INSERT INTO design.poi(event_id,name,poi_type_id,description,geometry,asset_id,event_map_id,event_map_version_id,map_component_identity_id,elevation_m,rotation_z,rotation_w,scale_x,scale_y,scale_z)
    VALUES (test_event_id,'Burger van POI B',v_poi_type_id,'Second standard burger van POI',
            public.ST_SetSRID(public.ST_MakePoint(-7.3002,55.0002),4326),standard_id,v_event_map_id,v_event_map_version_id,identity_b,13.0,
            0.7071067811865476,0.7071067811865476,1.2,1.0,0.8)
    RETURNING poi_id INTO poi_b;

    -- POI A defaults and POI B independent placement.
    IF NOT EXISTS (SELECT 1 FROM design.poi WHERE poi_id=poi_a AND rotation_x=0 AND rotation_y=0 AND rotation_z=0 AND rotation_w=1 AND scale_x=1 AND scale_y=1 AND scale_z=1) THEN
        RAISE EXCEPTION 'POI identity quaternion/scale defaults are incorrect.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM design.poi WHERE poi_id=poi_b AND elevation_m=13.0 AND rotation_z > 0.7 AND scale_x=1.2 AND scale_z=0.8) THEN
        RAISE EXCEPTION 'Independent POI transform was not retained.';
    END IF;

    -- Invalid transform values are rejected.
    BEGIN
        UPDATE design.poi SET scale_x=0 WHERE poi_id=poi_b;
        RAISE EXCEPTION 'Zero POI scale unexpectedly accepted.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE design.poi SET rotation_w=0.5 WHERE poi_id=poi_b;
        RAISE EXCEPTION 'Non-normalised quaternion unexpectedly accepted.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE design.poi SET scale_y='Infinity'::double precision WHERE poi_id=poi_b;
        RAISE EXCEPTION 'Infinite POI scale unexpectedly accepted.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE design.poi SET elevation_m='Infinity'::double precision WHERE poi_id=poi_b;
        RAISE EXCEPTION 'Infinite POI elevation unexpectedly accepted.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- Assign the current owner to each stable POI identity.
    INSERT INTO design.poi_ownership(map_component_identity_id,customer_id,valid_from)
    VALUES (identity_a,customer_a,now()-interval '1 minute');
    INSERT INTO design.poi_ownership(map_component_identity_id,customer_id,valid_from)
    VALUES (identity_b,customer_b,now());

    -- Overlapping ownership interval must be rejected.
    BEGIN
        INSERT INTO design.poi_ownership(map_component_identity_id,customer_id,valid_from)
        VALUES (identity_a,customer_b,now());
        RAISE EXCEPTION 'Overlapping POI ownership unexpectedly accepted.';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;

    -- Replacement applies only to POI A, despite both POIs sharing the standard asset.
    INSERT INTO design.event_map_version_asset_replacement(
        event_map_version_id,poi_id,standard_asset_id,replacement_asset_id
    ) VALUES (v_event_map_version_id,poi_a,standard_id,bespoke_id)
    RETURNING replacement_id INTO v_replacement_id;
    SELECT selected_customer_id,selected_grant_id INTO saved_customer_id,saved_grant_id
      FROM design.event_map_version_asset_replacement x WHERE x.replacement_id=v_replacement_id;
    IF saved_customer_id <> customer_a OR saved_grant_id <> commission_grant_id THEN
        RAISE EXCEPTION 'Replacement did not capture the current POI owner and active grant.';
    END IF;
    IF (SELECT count(*) FROM design.event_map_version_asset_replacement x WHERE x.event_map_version_id=v_event_map_version_id) <> 1 THEN
        RAISE EXCEPTION 'Replacement was not POI-specific; expected exactly one replacement.';
    END IF;

    -- Pin the exact Unity representation. Blender is intentionally omitted
    -- here: it is optional and must not block attendee-runtime approval.
    INSERT INTO design.event_map_version_asset_replacement_representation(
        replacement_id,replacement_asset_id,platform,asset_representation_id
    ) VALUES (v_replacement_id,bespoke_id,'UNITY',unity_rep_v1);
    IF (SELECT count(*) FROM design.event_map_version_asset_replacement_representation x WHERE x.replacement_id=v_replacement_id) <> 1 THEN
        RAISE EXCEPTION 'Expected exactly one Unity pin; optional Blender pin must not be mandatory.';
    END IF;

    -- A Unity representation cannot be pinned as Blender.
    BEGIN
        INSERT INTO design.event_map_version_asset_replacement_representation(
            replacement_id,replacement_asset_id,platform,asset_representation_id
        ) VALUES (v_replacement_id,bespoke_id,'BLENDER',unity_rep_v1);
        RAISE EXCEPTION 'Wrong-platform representation pin unexpectedly accepted.';
    EXCEPTION WHEN check_violation OR foreign_key_violation OR unique_violation THEN NULL;
    END;

    -- Move version through the existing lifecycle. First approval validates the
    -- active grant and Unity pin, records authorisation, and freezes the config.
    UPDATE design.event_map_version emv
       SET status='IN_REVIEW', submitted_at=now()
     WHERE emv.event_map_version_id=v_event_map_version_id;
    UPDATE design.event_map_version emv
       SET status='APPROVED', approved_at=now()
     WHERE emv.event_map_version_id=v_event_map_version_id;

    IF NOT EXISTS (SELECT 1 FROM design.event_map_version_asset_replacement_freeze f WHERE f.event_map_version_id=v_event_map_version_id) THEN
        RAISE EXCEPTION 'First-approval freeze was not recorded.';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM design.event_map_version_asset_replacement_authorisation a
         WHERE a.replacement_id=v_replacement_id AND authorising_customer_id=customer_a AND authorising_grant_id=commission_grant_id
    ) THEN
        RAISE EXCEPTION 'Approval-time customer/grant authorisation snapshot was not recorded.';
    END IF;

    -- A new current Unity revision supersedes v1; the approved version remains
    -- pinned to v1 and does not silently follow the latest revision.
    INSERT INTO design.asset_representation(asset_id,platform,representation_key,uri,revision,checksum)
    VALUES (bespoke_id,'UNITY','m023.unity.v2','https://assets.navder.invalid/m023/unity-v2',2,repeat('c',64))
    RETURNING asset_representation_id INTO unity_rep_v2;
    IF (SELECT status FROM design.asset_representation WHERE asset_representation_id=unity_rep_v1) <> 'SUPERSEDED' THEN
        RAISE EXCEPTION 'Prior Unity representation was not superseded.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM design.event_map_version_asset_replacement_representation x WHERE x.replacement_id=v_replacement_id AND platform='UNITY' AND asset_representation_id=unity_rep_v1) THEN
        RAISE EXCEPTION 'Approved replacement silently changed its exact Unity pin.';
    END IF;

    -- Revoking the grant and transferring POI ownership do not rewrite the
    -- approved authorisation snapshot or replacement.
    UPDATE design.asset_access_grant
       SET status='REVOKED', revoked_at=now()
     WHERE asset_access_grant_id=commission_grant_id;
    UPDATE design.poi_ownership
       SET valid_until=now()
     WHERE map_component_identity_id=identity_a AND customer_id=customer_a AND valid_until IS NULL;
    INSERT INTO design.poi_ownership(map_component_identity_id,customer_id,valid_from)
    VALUES (identity_a,customer_b,now());
    IF NOT EXISTS (
        SELECT 1 FROM design.event_map_version_asset_replacement_authorisation a
         WHERE a.replacement_id=v_replacement_id AND authorising_customer_id=customer_a AND authorising_grant_id=commission_grant_id
    ) THEN
        RAISE EXCEPTION 'Grant revocation/ownership transfer changed historical authorisation.';
    END IF;

    -- Retiring the bespoke asset preserves its identity, scan code and the
    -- already approved historical replacement reference.
    UPDATE design.asset SET status='RETIRED' WHERE asset_id=bespoke_id;
    IF NOT EXISTS (SELECT 1 FROM design.asset WHERE asset_id=bespoke_id AND status='RETIRED' AND scanning_code=scan_code) THEN
        RAISE EXCEPTION 'Retiring a bespoke asset removed or changed its permanent scan identity.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM design.event_map_version_asset_replacement WHERE replacement_id=v_replacement_id AND replacement_asset_id=bespoke_id) THEN
        RAISE EXCEPTION 'Asset retirement invalidated an approved historical replacement.';
    END IF;

    -- Normal retirement of a superseded representation preserves the pin.
    INSERT INTO design.asset_representation_retirement(asset_representation_id,retirement_class,reason,recorded_by)
    VALUES (unity_rep_v1,'NORMAL','Superseded test representation','migration-023-test');
    UPDATE design.asset_representation SET status='RETIRED' WHERE asset_representation_id=unity_rep_v1;
    IF NOT EXISTS (SELECT 1 FROM design.event_map_version_asset_replacement_representation x WHERE x.replacement_id=v_replacement_id AND platform='UNITY' AND asset_representation_id=unity_rep_v1) THEN
        RAISE EXCEPTION 'Normal retirement removed an existing approved pin.';
    END IF;

    -- Returning the Event Map Version to DRAFT does not unfreeze replacements.
    UPDATE design.event_map_version emv SET status='DRAFT' WHERE emv.event_map_version_id=v_event_map_version_id;
    BEGIN
        DELETE FROM design.event_map_version_asset_replacement x WHERE x.replacement_id=v_replacement_id;
        RAISE EXCEPTION 'Frozen replacement deletion unexpectedly succeeded.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        DELETE FROM design.event_map_version_asset_replacement_representation x WHERE x.replacement_id=v_replacement_id AND platform='UNITY';
        RAISE EXCEPTION 'Frozen representation-pin deletion unexpectedly succeeded.';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- The second POI still resolves to the standard asset: no replacement row.
    IF EXISTS (SELECT 1 FROM design.event_map_version_asset_replacement x WHERE x.event_map_version_id=v_event_map_version_id AND poi_id=poi_b) THEN
        RAISE EXCEPTION 'Unreplaced POI unexpectedly acquired a bespoke replacement.';
    END IF;
    IF (SELECT asset_id FROM design.poi WHERE poi_id=poi_b) <> standard_id THEN
        RAISE EXCEPTION 'Second POI standard asset reference was changed.';
    END IF;

    RAISE NOTICE 'PASS: customers, commission, scanning codes, grants, standard assets, POI transforms, POI-specific replacements, exact platform pins, first-approval authorisation/freeze, revocation, transfer and normal retirement.';
    RAISE NOTICE 'All Migration 023 behavioural test fixtures will be rolled back.';
END;
$tests$;
ROLLBACK;
