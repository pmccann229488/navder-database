-- Navder Studio v0.8.8
-- Targeted, idempotent read permissions for the navigation graph loader.
--
-- Run against navder_migration_test as the database/schema owner or a
-- sufficiently privileged DBA role. This script changes privileges only.
-- It does not change table data, ownership, role membership, or RLS policies.

BEGIN;

DO $preflight$
DECLARE
    v_database text := current_database();
    v_role_exists boolean;
    v_missing text;
    v_table text;
    v_required_tables text[] := ARRAY[
        'path',
        'path_segment',
        'path_segment_membership_claim',
        'crossing',
        'junction',
        'path_endpoint',
        'path_connector',
        'zone_connector',
        'terminus',
        'ramp',
        'ramp_path_segment',
        'flight',
        'flight_path_segment',
        'escalator',
        'escalator_path_segment',
        'elevator_stop_connection',
        'elevator_stop'
    ];
BEGIN
    IF v_database NOT IN ('navder_migration_test', 'navder_test') THEN
        RAISE EXCEPTION
            'Refusing to change privileges in database "%". Allowed databases: navder_migration_test, navder_test.',
            v_database;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = 'navder_studio_design_rw'
          AND rolcanlogin
          AND NOT rolsuper
          AND NOT rolbypassrls
    )
    INTO v_role_exists;

    IF NOT v_role_exists THEN
        RAISE EXCEPTION
            'Expected non-superuser LOGIN role navder_studio_design_rw was not found, or it has unsafe role attributes.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_namespace WHERE nspname = 'design'
    ) THEN
        RAISE EXCEPTION 'Required schema design does not exist.';
    END IF;

    FOREACH v_table IN ARRAY v_required_tables LOOP
        IF to_regclass(format('%I.%I', 'design', v_table)) IS NULL THEN
            RAISE EXCEPTION 'Required graph-loader table design.% does not exist.', v_table;
        END IF;
    END LOOP;
END
$preflight$;

-- The role needs schema USAGE to resolve design.<table> names.
GRANT USAGE ON SCHEMA design TO navder_studio_design_rw;

-- Grant SELECT only on the exact tables read by the navigation graph loader.
GRANT SELECT ON TABLE
    design.path,
    design.path_segment,
    design.path_segment_membership_claim,
    design.crossing,
    design.junction,
    design.path_endpoint,
    design.path_connector,
    design.zone_connector,
    design.terminus,
    design.ramp,
    design.ramp_path_segment,
    design.flight,
    design.flight_path_segment,
    design.escalator,
    design.escalator_path_segment,
    design.elevator_stop_connection,
    design.elevator_stop
TO navder_studio_design_rw;

-- Verify the effective privileges before committing.
DO $verify$
DECLARE
    v_missing text;
BEGIN
    IF NOT has_schema_privilege(
        'navder_studio_design_rw', 'design', 'USAGE'
    ) THEN
        RAISE EXCEPTION
            'Verification failed: navder_studio_design_rw lacks USAGE on schema design.';
    END IF;

    SELECT string_agg(t.table_name, ', ' ORDER BY t.table_name)
    INTO v_missing
    FROM (VALUES
        ('path'),
        ('path_segment'),
        ('path_segment_membership_claim'),
        ('crossing'),
        ('junction'),
        ('path_endpoint'),
        ('path_connector'),
        ('zone_connector'),
        ('terminus'),
        ('ramp'),
        ('ramp_path_segment'),
        ('flight'),
        ('flight_path_segment'),
        ('escalator'),
        ('escalator_path_segment'),
        ('elevator_stop_connection'),
        ('elevator_stop')
    ) AS t(table_name)
    WHERE NOT has_table_privilege(
        'navder_studio_design_rw',
        format('%I.%I', 'design', t.table_name),
        'SELECT'
    );

    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION
            'Verification failed: missing SELECT on: %', v_missing;
    END IF;

    RAISE NOTICE
        'PASS: navder_studio_design_rw has design.USAGE and SELECT on all 17 graph-loader tables.';
END
$verify$;

COMMIT;
