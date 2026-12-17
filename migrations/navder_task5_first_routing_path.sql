/*
Navder Task 5 — first Routing Path fixture
Target: navder_migration_test only
Event Map: 9900240004
Event Map Version: 9900240005 (must remain DRAFT)
Zone: 1 — Task 5 Synthetic Test Zone

Creates:
  1. One additional Zone Connector at the existing Path Connector
     9900241530 ("Transition to landing") on Path 9900241301.
     Its geometry and navigation level are copied from that Path Connector.
  2. One Routing Path from existing Zone Connector 1 to the new connector.
  3. One routing_path_path membership associating physical Path 9900241301.

This is a deliberately small cross-level test route:
  start: (1,1,0), Ground, existing Zone Connector 1
  end:   (3,3,4), Upper, copied from Path Connector 9900241530
  eligible physical Path: 9900241301, "Task 5 transition test path"

The route definition is not a claim that Navigation Core has validated the
network. Full Refresh Validation remains a Studio/Navigation Core workflow.

Run only against navder_migration_test:
  psql -X -v ON_ERROR_STOP=1 -1 -d navder_migration_test \
    -f navder_task5_first_routing_path.sql
*/

DO $create$
DECLARE
    v_zone_id bigint;
    v_event_map_id bigint;
    v_zone_connector_identity_id bigint;
    v_zone_connector_id bigint;
    v_routing_path_identity_id bigint;
    v_routing_path_id bigint;
    v_source_geometry geometry;
    v_navigation_level_id bigint;
BEGIN
    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION
          'Refusing to run: expected navder_migration_test, connected to %',
          current_database();
    END IF;

    SELECT z.zone_id, z.event_map_id
      INTO v_zone_id, v_event_map_id
    FROM design.zone z
    WHERE z.zone_id = 1
      AND z.event_map_id = 9900240004
      AND z.event_map_version_id = 9900240005;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Expected Task 5 Zone 1 in Event Map Version 9900240005';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM design.event_map_version
        WHERE event_map_id = 9900240004
          AND event_map_version_id = 9900240005
          AND status = 'DRAFT'
          AND geometry_contract_version = 'NAVDER_ENU_3D_V1'
    ) THEN
        RAISE EXCEPTION 'Expected Event Map Version 9900240005 to remain DRAFT under NAVDER_ENU_3D_V1';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM design.routing_path rp
        WHERE rp.event_map_version_id = 9900240005
    ) THEN
        RAISE EXCEPTION 'A Routing Path already exists for this fixture version; refusing duplicate setup';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM design.zone_connector
        WHERE event_map_version_id = 9900240005
          AND zone_id = v_zone_id
          AND name = 'Task 5 Connector D'
    ) THEN
        RAISE EXCEPTION 'Task 5 Connector D already exists; refusing duplicate setup';
    END IF;

    -- The start is the existing Zone Connector A.
    IF NOT EXISTS (
        SELECT 1
        FROM design.zone_connector zc
        WHERE zc.zone_connector_id = 1
          AND zc.zone_id = v_zone_id
          AND zc.event_map_version_id = 9900240005
          AND zc.geometry = ST_GeomFromEWKT('SRID=0;POINT Z(1 1 0)')
          AND zc.navigation_level_id = 9900241101
    ) THEN
        RAISE EXCEPTION 'Existing start Zone Connector 1 does not match the inspected fixture';
    END IF;

    -- The endpoint is copied from a named, existing connector on the same
    -- physical Path that will be associated with this Routing Path.
    SELECT pc.geometry, pc.navigation_level_id
      INTO v_source_geometry, v_navigation_level_id
    FROM design.path_connector pc
    WHERE pc.path_connector_id = 9900241530
      AND pc.path_id = 9900241301
      AND pc.event_map_version_id = 9900240005
      AND pc.name = 'Transition to landing';

    IF NOT FOUND
       OR v_source_geometry IS NULL
       OR v_navigation_level_id IS DISTINCT FROM 9900241102
       OR v_source_geometry IS DISTINCT FROM ST_GeomFromEWKT('SRID=0;POINT Z(3 3 4)') THEN
        RAISE EXCEPTION 'Expected Path Connector 9900241530 at (3,3,4) on Upper level';
    END IF;

    IF NOT ST_Covers(
        (SELECT ST_Force2D(geometry) FROM design.zone WHERE zone_id = v_zone_id),
        ST_Force2D(v_source_geometry)
    ) THEN
        RAISE EXCEPTION 'Proposed endpoint connector is outside the Zone';
    END IF;

    -- Allocate a new stable identity for the additional Zone Connector.
    INSERT INTO design.map_component_identity (
        event_map_id,
        component_type
    )
    VALUES (v_event_map_id, 'ZONE_CONNECTOR')
    RETURNING map_component_identity_id
      INTO v_zone_connector_identity_id;

    INSERT INTO design.zone_connector (
        zone_id,
        name,
        connector_type,
        description,
        event_map_id,
        event_map_version_id,
        map_component_identity_id,
        geometry,
        navigation_level_id
    )
    VALUES (
        v_zone_id,
        'Task 5 Connector D',
        'ACCESS',
        'Synthetic test endpoint copied from Path Connector 9900241530 (Transition to landing) on Path 9900241301.',
        v_event_map_id,
        9900240005,
        v_zone_connector_identity_id,
        v_source_geometry,
        v_navigation_level_id
    )
    RETURNING zone_connector_id
      INTO v_zone_connector_id;

    -- Allocate the Routing Path stable identity.
    INSERT INTO design.map_component_identity (
        event_map_id,
        component_type
    )
    VALUES (v_event_map_id, 'ROUTING_PATH')
    RETURNING map_component_identity_id
      INTO v_routing_path_identity_id;

    INSERT INTO design.routing_path (
        event_map_id,
        event_map_version_id,
        zone_id,
        map_component_identity_id,
        name,
        description,
        display_colour,
        start_zone_connector_id,
        endpoint_kind,
        endpoint_zone_connector_id
    )
    VALUES (
        v_event_map_id,
        9900240005,
        v_zone_id,
        v_routing_path_identity_id,
        'Task 5 Ground-to-Upper Test Route',
        'First synthetic Routing Path fixture. Starts at existing Ground Zone Connector A and ends at Connector D, copied from the existing Upper landing on physical Path 9900241301.',
        '#1F77B4',
        1,
        'ZONE_CONNECTOR',
        v_zone_connector_id
    )
    RETURNING routing_path_id
      INTO v_routing_path_id;

    INSERT INTO design.routing_path_path (
        event_map_version_id,
        routing_path_id,
        path_id
    )
    VALUES (
        9900240005,
        v_routing_path_id,
        9900241301
    );

    -- Explicit assertions before the transaction commits.
    IF NOT EXISTS (
        SELECT 1
        FROM design.routing_path rp
        JOIN design.routing_path_path rpp
          ON rpp.event_map_version_id = rp.event_map_version_id
         AND rpp.routing_path_id = rp.routing_path_id
        WHERE rp.routing_path_id = v_routing_path_id
          AND rp.start_zone_connector_id = 1
          AND rp.endpoint_zone_connector_id = v_zone_connector_id
          AND rp.endpoint_kind = 'ZONE_CONNECTOR'
          AND rpp.path_id = 9900241301
    ) THEN
        RAISE EXCEPTION 'Routing Path or physical Path membership verification failed';
    END IF;

    RAISE NOTICE
      'PASS: Routing Path %, endpoint Zone Connector %, identity %, route identity %',
      v_routing_path_id,
      v_zone_connector_id,
      v_zone_connector_identity_id,
      v_routing_path_identity_id;
END;
$create$;

SELECT
    rp.routing_path_id,
    rp.name AS routing_path_name,
    rp.display_colour,
    rp.event_map_id,
    rp.event_map_version_id,
    rp.zone_id,
    start_zc.zone_connector_id AS start_zone_connector_id,
    start_zc.name AS start_name,
    start_zc.navigation_level_id AS start_navigation_level_id,
    ST_AsEWKT(start_zc.geometry) AS start_geometry,
    rp.endpoint_kind,
    end_zc.zone_connector_id AS endpoint_zone_connector_id,
    end_zc.name AS endpoint_name,
    end_zc.navigation_level_id AS endpoint_navigation_level_id,
    ST_AsEWKT(end_zc.geometry) AS endpoint_geometry,
    p.path_id,
    p.name AS physical_path_name
FROM design.routing_path rp
JOIN design.zone_connector start_zc
  ON start_zc.event_map_version_id = rp.event_map_version_id
 AND start_zc.zone_id = rp.zone_id
 AND start_zc.zone_connector_id = rp.start_zone_connector_id
JOIN design.zone_connector end_zc
  ON end_zc.event_map_version_id = rp.event_map_version_id
 AND end_zc.zone_id = rp.zone_id
 AND end_zc.zone_connector_id = rp.endpoint_zone_connector_id
JOIN design.routing_path_path rpp
  ON rpp.event_map_version_id = rp.event_map_version_id
 AND rpp.routing_path_id = rp.routing_path_id
JOIN design.path p
  ON p.event_map_version_id = rpp.event_map_version_id
 AND p.path_id = rpp.path_id
WHERE rp.event_map_version_id = 9900240005
ORDER BY rp.routing_path_id;
