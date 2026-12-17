/*
Navder synthetic Routing Path fixture — Zone and Zone Connectors
Target database: navder_migration_test
Target Event Map Version: 9900240005 (DRAFT)
Event Map: 9900240004
Base Map Version: 9900240003 (TASK5 SYNTHETIC FIXTURE)

This script creates:
  - one Zone containing the existing Task 5 physical-path fixture network;
  - three Zone Connectors coincident with existing Path Connectors:
      * start of path 9900241301 at (1,1,0), using its existing navigation level;
      * start of path 9900243301 at (20,20,0), using its existing navigation level;
      * start of path 9900243308 at (30,30,0), using its existing navigation level.

It reuses existing active component identities:
  Zone:            9900241030
  Zone Connectors: 9900241031, 9900241032, 9900241033

The local polygon is deliberately a synthetic fixture boundary, not a surveyed
venue boundary or a real-world geographic claim. It encloses the currently
inspected Task 5 test geometry (XY range 0..32) with a 1 m margin.

Run only against navder_migration_test:
  psql -X -v ON_ERROR_STOP=1 -1 -d navder_migration_test \
    -f navder_task5_zone_fixture.sql
*/

DO $preflight$
DECLARE
    v_status text;
    v_event_map_id bigint;
    v_base_map_version_id bigint;
    v_identity_count integer;
    v_connector_count integer;
    v_zone_geometry geometry;
BEGIN
    IF current_database() <> 'navder_migration_test' THEN
        RAISE EXCEPTION
          'Refusing to run: expected database navder_migration_test, connected to %',
          current_database();
    END IF;

    SELECT emv.status, emv.event_map_id, emv.base_map_version_id
      INTO v_status, v_event_map_id, v_base_map_version_id
    FROM design.event_map_version emv
    WHERE emv.event_map_version_id = 9900240005;

    IF NOT FOUND
       OR v_status <> 'DRAFT'
       OR v_event_map_id <> 9900240004
       OR v_base_map_version_id <> 9900240003 THEN
        RAISE EXCEPTION
          'Unexpected Event Map Version fixture identity/status; refusing to write';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM design.event_map_version
        WHERE event_map_version_id = 9900240005
          AND geometry_contract_version = 'NAVDER_ENU_3D_V1'
    ) THEN
        RAISE EXCEPTION 'Expected NAVDER_ENU_3D_V1 geometry contract';
    END IF;

    SELECT count(*)
      INTO v_identity_count
    FROM design.map_component_identity
    WHERE event_map_id = 9900240004
      AND retired_at IS NULL
      AND (
          (map_component_identity_id = 9900241030 AND component_type = 'ZONE')
          OR
          (map_component_identity_id IN (9900241031,9900241032,9900241033)
             AND component_type = 'ZONE_CONNECTOR')
      );

    IF v_identity_count <> 4 THEN
        RAISE EXCEPTION
          'Expected four existing active Zone/Zone Connector identities; found %',
          v_identity_count;
    END IF;

    IF EXISTS (
        SELECT 1 FROM design.zone
        WHERE event_map_version_id = 9900240005
    ) OR EXISTS (
        SELECT 1 FROM design.zone_connector
        WHERE event_map_version_id = 9900240005
    ) THEN
        RAISE EXCEPTION
          'Zone or Zone Connector rows already exist for version 9900240005; refusing duplicate fixture creation';
    END IF;

    v_zone_geometry :=
      ST_GeomFromEWKT(
        'SRID=0;POLYGON Z ((-1 -1 0, 33 -1 0, 33 33 0, -1 33 0, -1 -1 0))'
      );

    IF ST_IsEmpty(v_zone_geometry)
       OR NOT ST_IsValid(v_zone_geometry)
       OR ST_SRID(v_zone_geometry) <> 0
       OR ST_NDims(v_zone_geometry) <> 3 THEN
        RAISE EXCEPTION 'Proposed synthetic Zone geometry failed validity/SRID/dimension checks';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM design.path_segment ps
        WHERE ps.event_map_version_id = 9900240005
          AND ps.geometry IS NOT NULL
          AND NOT ST_Covers(
                ST_Force2D(v_zone_geometry),
                ST_Force2D(ps.geometry)
              )
    ) THEN
        RAISE EXCEPTION
          'At least one existing Path Segment lies outside the proposed Zone boundary';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM design.path_connector pc
        WHERE pc.event_map_version_id = 9900240005
          AND pc.geometry IS NOT NULL
          AND NOT ST_Covers(
                ST_Force2D(v_zone_geometry),
                ST_Force2D(pc.geometry)
              )
    ) THEN
        RAISE EXCEPTION
          'At least one existing Path Connector lies outside the proposed Zone boundary';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM design.junction j
        WHERE j.event_map_version_id = 9900240005
          AND j.geometry IS NOT NULL
          AND NOT ST_Covers(
                ST_Force2D(v_zone_geometry),
                ST_Force2D(j.geometry)
              )
    ) THEN
        RAISE EXCEPTION
          'At least one existing Junction lies outside the proposed Zone boundary';
    END IF;

    -- Each Zone Connector must coincide with exactly one existing Path Connector
    -- on the intended fixture Path. Its navigation level is copied, not guessed.
    SELECT count(*)
      INTO v_connector_count
    FROM (
        VALUES
          (9900241301::bigint, 1::double precision, 1::double precision, 0::double precision),
          (9900243301::bigint,20::double precision,20::double precision,0::double precision),
          (9900243308::bigint,30::double precision,30::double precision,0::double precision)
    ) AS expected(path_id,x,y,z)
    WHERE (
        SELECT count(*)
        FROM design.path_connector pc
        WHERE pc.event_map_version_id = 9900240005
          AND pc.path_id = expected.path_id
          AND ST_X(pc.geometry) = expected.x
          AND ST_Y(pc.geometry) = expected.y
          AND ST_Z(pc.geometry) = expected.z
          AND pc.navigation_level_id IS NOT NULL
    ) = 1;

    IF v_connector_count <> 3 THEN
        RAISE EXCEPTION
          'Expected exactly one matching, level-assigned Path Connector at each of the three fixture positions; validated %',
          v_connector_count;
    END IF;
END;
$preflight$;

WITH new_zone AS (
    INSERT INTO design.zone (
        event_id,
        name,
        description,
        event_map_id,
        event_map_version_id,
        map_component_identity_id,
        geometry
    )
    SELECT
        em.event_id,
        'Task 5 Synthetic Test Zone',
        'Synthetic test-only Zone enclosing the existing Task 5 physical-path fixtures. Not a surveyed venue boundary.',
        9900240004,
        9900240005,
        9900241030,
        ST_GeomFromEWKT(
          'SRID=0;POLYGON Z ((-1 -1 0, 33 -1 0, 33 33 0, -1 33 0, -1 -1 0))'
        )
    FROM design.event_map em
    WHERE em.event_map_id = 9900240004
    RETURNING zone_id
),
connector_specs(
    map_component_identity_id,
    path_id,
    x,
    y,
    z,
    name,
    description
) AS (
    VALUES
      (9900241031::bigint,9900241301::bigint,1::double precision,1::double precision,0::double precision,
       'Task 5 Connector A',
       'Test connector coincident with the existing start-side Path Connector on Task 5 transition test path.'),
      (9900241032::bigint,9900243301::bigint,20::double precision,20::double precision,0::double precision,
       'Task 5 Connector B',
       'Test connector coincident with the existing start-side Path Connector on Case 45 concurrent membership path.'),
      (9900241033::bigint,9900243308::bigint,30::double precision,30::double precision,0::double precision,
       'Task 5 Connector C',
       'Test connector coincident with the existing Path Connector on Case 47 rollback path.')
)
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
SELECT
    z.zone_id,
    s.name,
    'ACCESS',
    s.description,
    9900240004,
    9900240005,
    s.map_component_identity_id,
    pc.geometry,
    pc.navigation_level_id
FROM new_zone z
CROSS JOIN connector_specs s
JOIN design.path_connector pc
  ON pc.event_map_version_id = 9900240005
 AND pc.path_id = s.path_id
 AND ST_X(pc.geometry) = s.x
 AND ST_Y(pc.geometry) = s.y
 AND ST_Z(pc.geometry) = s.z
 AND pc.navigation_level_id IS NOT NULL;

-- Post-write assertions. Any failure aborts the -1 transaction.
DO $verify$
DECLARE
    v_zone_id bigint;
    v_zone_count integer;
    v_connector_count integer;
    v_bad_segments integer;
    v_bad_path_connectors integer;
    v_bad_junctions integer;
    v_bad_zone_connectors integer;
BEGIN
    SELECT count(*), min(zone_id)
      INTO v_zone_count, v_zone_id
    FROM design.zone
    WHERE event_map_version_id = 9900240005
      AND map_component_identity_id = 9900241030;

    IF v_zone_count <> 1 THEN
        RAISE EXCEPTION 'Expected exactly one inserted test Zone; found %', v_zone_count;
    END IF;

    SELECT count(*)
      INTO v_connector_count
    FROM design.zone_connector
    WHERE event_map_version_id = 9900240005
      AND zone_id = v_zone_id
      AND map_component_identity_id IN (9900241031,9900241032,9900241033);

    IF v_connector_count <> 3 THEN
        RAISE EXCEPTION 'Expected exactly three inserted test Zone Connectors; found %', v_connector_count;
    END IF;

    SELECT count(*) INTO v_bad_segments
    FROM design.path_segment ps
    JOIN design.zone z
      ON z.event_map_version_id = ps.event_map_version_id
     AND z.zone_id = v_zone_id
    WHERE ps.event_map_version_id = 9900240005
      AND NOT ST_Covers(ST_Force2D(z.geometry), ST_Force2D(ps.geometry));

    SELECT count(*) INTO v_bad_path_connectors
    FROM design.path_connector pc
    JOIN design.zone z
      ON z.event_map_version_id = pc.event_map_version_id
     AND z.zone_id = v_zone_id
    WHERE pc.event_map_version_id = 9900240005
      AND NOT ST_Covers(ST_Force2D(z.geometry), ST_Force2D(pc.geometry));

    SELECT count(*) INTO v_bad_junctions
    FROM design.junction j
    JOIN design.zone z
      ON z.event_map_version_id = j.event_map_version_id
     AND z.zone_id = v_zone_id
    WHERE j.event_map_version_id = 9900240005
      AND NOT ST_Covers(ST_Force2D(z.geometry), ST_Force2D(j.geometry));

    SELECT count(*) INTO v_bad_zone_connectors
    FROM design.zone_connector zc
    JOIN design.zone z
      ON z.event_map_version_id = zc.event_map_version_id
     AND z.zone_id = zc.zone_id
    WHERE zc.event_map_version_id = 9900240005
      AND NOT ST_Covers(ST_Force2D(z.geometry), ST_Force2D(zc.geometry));

    IF v_bad_segments <> 0 OR v_bad_path_connectors <> 0
       OR v_bad_junctions <> 0 OR v_bad_zone_connectors <> 0 THEN
        RAISE EXCEPTION
          'Containment verification failed: segments %, Path Connectors %, Junctions %, Zone Connectors %',
          v_bad_segments, v_bad_path_connectors, v_bad_junctions, v_bad_zone_connectors;
    END IF;

    RAISE NOTICE
      'PASS: Zone % contains all Path Segments, Path Connectors, Junctions and all three Zone Connectors for Event Map Version 9900240005',
      v_zone_id;
END;
$verify$;

-- Result summary for psql output.
SELECT
    z.zone_id,
    z.name AS zone_name,
    z.event_map_id,
    z.event_map_version_id,
    ST_AsEWKT(z.geometry) AS local_enu_geometry,
    zc.zone_connector_id,
    zc.name AS zone_connector_name,
    zc.navigation_level_id,
    ST_AsEWKT(zc.geometry) AS connector_geometry
FROM design.zone z
JOIN design.zone_connector zc
  ON zc.event_map_version_id = z.event_map_version_id
 AND zc.zone_id = z.zone_id
WHERE z.event_map_version_id = 9900240005
ORDER BY zc.zone_connector_id;
