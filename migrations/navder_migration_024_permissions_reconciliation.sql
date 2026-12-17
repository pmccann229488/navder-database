-- ============================================================================
-- Navder Migration 024 permissions reconciliation
-- Target: navder ONLY
--
-- Purpose:
--   Reconcile the direct ACLs for navder_studio_design_rw on the existing
--   design tables/sequences to the ACLs in the supplied
--   navder_migration_test_current_schema.sql export.
--
-- Scope:
--   * 23 existing design tables
--   * 20 existing design sequences
--   * design schema USAGE for navder_studio_design_rw
--
-- This script does NOT:
--   * change table/function/trigger/sequence definitions or data;
--   * change ownership;
--   * change role attributes or role memberships;
--   * change privileges for any other role;
--   * change the narrow UPDATE(status) grant to
--     navder_studio_approval_executor.
--
-- Run as the database superuser/owner. Transactional: any failed preflight or
-- postflight assertion rolls the entire script back.
-- ============================================================================

\set ON_ERROR_STOP on

BEGIN;

DO $preflight$
DECLARE
    v_is_superuser boolean;
    v_missing text;
BEGIN
    IF current_database() <> 'navder' THEN
        RAISE EXCEPTION 'Wrong database: expected navder, connected to %',
            current_database();
    END IF;

    SELECT rolsuper INTO v_is_superuser
    FROM pg_roles
    WHERE rolname = current_user;

    IF NOT COALESCE(v_is_superuser, false) THEN
        RAISE EXCEPTION
            'Run this reconciliation as a PostgreSQL superuser; current_user=%',
            current_user;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='navder_studio_design_rw') THEN
        RAISE EXCEPTION 'Required role navder_studio_design_rw does not exist';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='navder_studio_approval_executor') THEN
        RAISE EXCEPTION 'Required role navder_studio_approval_executor does not exist';
    END IF;

    SELECT string_agg(x, ', ') INTO v_missing
    FROM (
        SELECT unnest(ARRAY[
        'base_map',
        'elevator',
        'escalator',
        'event',
        'event_beacon',
        'event_map',
        'event_map_version',
        'flight',
        'junction',
        'map_component_identity',
        'path',
        'path_connector',
        'path_endpoint',
        'path_segment',
        'poi',
        'poi_item',
        'ramp',
        'staircase',
        'terminus',
        'traversal_destination',
        'traversal_path',
        'zone',
        'zone_connector'
        ]) AS x
        EXCEPT
        SELECT c.relname
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='design' AND c.relkind IN ('r','p')
    ) missing;

    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Missing expected design tables: %', v_missing;
    END IF;

    SELECT string_agg(x, ', ') INTO v_missing
    FROM (
        SELECT unnest(ARRAY[
        'elevator_elevator_id_seq',
        'escalator_escalator_id_seq',
        'event_beacon_event_beacon_id_seq',
        'event_map_version_event_map_version_id_seq',
        'flight_flight_id_seq',
        'junction_junction_id_seq',
        'map_component_identity_map_component_identity_id_seq',
        'path_connector_path_connector_id_seq',
        'path_endpoint_path_endpoint_id_seq',
        'path_path_id_seq',
        'path_segment_path_segment_id_seq',
        'poi_item_poi_item_id_seq',
        'poi_poi_id_seq',
        'ramp_ramp_id_seq',
        'staircase_staircase_id_seq',
        'terminus_terminus_id_seq',
        'traversal_destination_traversal_destination_id_seq',
        'traversal_path_traversal_path_id_seq',
        'zone_connector_zone_connector_id_seq',
        'zone_zone_id_seq'
        ]) AS x
        EXCEPT
        SELECT c.relname
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='design' AND c.relkind='S'
    ) missing;

    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Missing expected design sequences: %', v_missing;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='design'
          AND c.relname = ANY (ARRAY[
        'base_map',
        'elevator',
        'escalator',
        'event',
        'event_beacon',
        'event_map',
        'event_map_version',
        'flight',
        'junction',
        'map_component_identity',
        'path',
        'path_connector',
        'path_endpoint',
        'path_segment',
        'poi',
        'poi_item',
        'ramp',
        'staircase',
        'terminus',
        'traversal_destination',
        'traversal_path',
        'zone',
        'zone_connector'
        ])
          AND pg_get_userbyid(c.relowner)='navder_studio_design_rw'
    ) THEN
        RAISE EXCEPTION
            'navder_studio_design_rw owns one or more target tables; ACL revocation would not remove owner privileges';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='design'
          AND c.relname = ANY (ARRAY[
        'elevator_elevator_id_seq',
        'escalator_escalator_id_seq',
        'event_beacon_event_beacon_id_seq',
        'event_map_version_event_map_version_id_seq',
        'flight_flight_id_seq',
        'junction_junction_id_seq',
        'map_component_identity_map_component_identity_id_seq',
        'path_connector_path_connector_id_seq',
        'path_endpoint_path_endpoint_id_seq',
        'path_path_id_seq',
        'path_segment_path_segment_id_seq',
        'poi_item_poi_item_id_seq',
        'poi_poi_id_seq',
        'ramp_ramp_id_seq',
        'staircase_staircase_id_seq',
        'terminus_terminus_id_seq',
        'traversal_destination_traversal_destination_id_seq',
        'traversal_path_traversal_path_id_seq',
        'zone_connector_zone_connector_id_seq',
        'zone_zone_id_seq'
        ])
          AND pg_get_userbyid(c.relowner)='navder_studio_design_rw'
    ) THEN
        RAISE EXCEPTION
            'navder_studio_design_rw owns one or more target sequences; ACL revocation would not remove owner privileges';
    END IF;
END
$preflight$;

-- Remove table-level and column-level privileges for the authoring role on
-- the 23 tables whose ACLs differ from the test export.
REVOKE ALL PRIVILEGES ON TABLE design.base_map FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.elevator FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.escalator FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.event FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.event_beacon FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.event_map FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.event_map_version FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.flight FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.junction FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.map_component_identity FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.path FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.path_connector FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.path_endpoint FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.path_segment FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.poi FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.poi_item FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.ramp FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.staircase FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.terminus FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.traversal_destination FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.traversal_path FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.zone FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON TABLE design.zone_connector FROM navder_studio_design_rw;

-- REVOKE ALL ON TABLE does not reliably communicate the intended removal of
-- separately granted column privileges. Explicitly remove every column-level
-- privilege for this role on the same tables.
DO $column_revokes$
DECLARE
    r record;
BEGIN
    FOR r IN
        SELECT n.nspname, c.relname, a.attname
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        JOIN pg_attribute a ON a.attrelid=c.oid
        WHERE n.nspname='design'
          AND c.relname = ANY (ARRAY[
        'base_map',
        'elevator',
        'escalator',
        'event',
        'event_beacon',
        'event_map',
        'event_map_version',
        'flight',
        'junction',
        'map_component_identity',
        'path',
        'path_connector',
        'path_endpoint',
        'path_segment',
        'poi',
        'poi_item',
        'ramp',
        'staircase',
        'terminus',
        'traversal_destination',
        'traversal_path',
        'zone',
        'zone_connector'
          ])
          AND c.relkind IN ('r','p')
          AND a.attnum > 0
          AND NOT a.attisdropped
    LOOP
        EXECUTE format(
            'REVOKE ALL PRIVILEGES (%I) ON TABLE %I.%I FROM %I',
            r.attname, r.nspname, r.relname, 'navder_studio_design_rw'
        );
    END LOOP;
END
$column_revokes$;

-- The test export does not grant schema USAGE directly to design_rw.
-- The trusted API login obtains schema USAGE through approval_executor.
REVOKE USAGE ON SCHEMA design FROM navder_studio_design_rw;

-- Restore only the explicit SELECT grants present in the test schema export.
GRANT SELECT ON TABLE design.elevator TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.escalator TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.event_map_version TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.flight TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.junction TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.path_connector TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.path_endpoint TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.path_segment TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.poi TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.ramp TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.staircase TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.terminus TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.traversal_path TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.zone TO navder_studio_design_rw;
GRANT SELECT ON TABLE design.zone_connector TO navder_studio_design_rw;

-- The test export contains no direct sequence grants to design_rw for these
-- sequences.
REVOKE ALL PRIVILEGES ON SEQUENCE design.elevator_elevator_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.escalator_escalator_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.event_beacon_event_beacon_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.event_map_version_event_map_version_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.flight_flight_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.junction_junction_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.map_component_identity_map_component_identity_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.path_connector_path_connector_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.path_endpoint_path_endpoint_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.path_path_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.path_segment_path_segment_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.poi_item_poi_item_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.poi_poi_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.ramp_ramp_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.staircase_staircase_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.terminus_terminus_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.traversal_destination_traversal_destination_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.traversal_path_traversal_path_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.zone_connector_zone_connector_id_seq FROM navder_studio_design_rw;
REVOKE ALL PRIVILEGES ON SEQUENCE design.zone_zone_id_seq FROM navder_studio_design_rw;

-- Postflight: preserve the narrow approval capability and verify that the
-- authoring role cannot update Event Map Version status.
DO $postflight$
DECLARE
    t text;
BEGIN
    IF has_schema_privilege(
        'navder_studio_approval_executor', 'design', 'USAGE'
    ) IS NOT TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: approval_executor lacks design schema USAGE';
    END IF;

    IF has_column_privilege(
        'navder_studio_approval_executor',
        'design.event_map_version',
        'status',
        'UPDATE'
    ) IS NOT TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: approval_executor lacks column-level UPDATE(status)';
    END IF;

    IF has_table_privilege(
        'navder_studio_approval_executor',
        'design.event_map_version',
        'UPDATE'
    ) IS TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: approval_executor unexpectedly has table-level UPDATE';
    END IF;

    IF has_table_privilege(
        'navder_studio_approval_executor',
        'design.event_map_version',
        'SELECT'
    ) IS TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: approval_executor unexpectedly has SELECT on event_map_version';
    END IF;

    IF has_table_privilege(
        'navder_studio_design_rw',
        'design.event_map_version',
        'UPDATE'
    ) IS TRUE
       OR has_column_privilege(
        'navder_studio_design_rw',
        'design.event_map_version',
        'status',
        'UPDATE'
    ) IS TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: design_rw still has effective UPDATE on event_map_version';
    END IF;

    IF has_table_privilege(
        'navder_studio_design_rw',
        'design.event_map_version',
        'SELECT'
    ) IS NOT TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: design_rw lost SELECT on event_map_version';
    END IF;

    FOREACH t IN ARRAY ARRAY[
        'base_map',
        'elevator',
        'escalator',
        'event',
        'event_beacon',
        'event_map',
        'event_map_version',
        'flight',
        'junction',
        'map_component_identity',
        'path',
        'path_connector',
        'path_endpoint',
        'path_segment',
        'poi',
        'poi_item',
        'ramp',
        'staircase',
        'terminus',
        'traversal_destination',
        'traversal_path',
        'zone',
        'zone_connector'
    ]
    LOOP
        IF has_table_privilege('navder_studio_design_rw',
                               format('design.%I', t), 'INSERT')
           OR has_table_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'UPDATE')
           OR has_table_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'DELETE')
           OR has_table_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'TRUNCATE')
           OR has_table_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'REFERENCES')
           OR has_table_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'TRIGGER') THEN
            RAISE EXCEPTION
                'Postflight failed: design_rw retains write/administrative privilege on design.%', t;
        END IF;
    END LOOP;

    IF has_schema_privilege(
        'navder_studio_design_rw', 'design', 'USAGE'
    ) IS TRUE THEN
        RAISE EXCEPTION
            'Postflight failed: design_rw still has effective schema USAGE; check role memberships';
    END IF;

    FOREACH t IN ARRAY ARRAY[
        'elevator_elevator_id_seq',
        'escalator_escalator_id_seq',
        'event_beacon_event_beacon_id_seq',
        'event_map_version_event_map_version_id_seq',
        'flight_flight_id_seq',
        'junction_junction_id_seq',
        'map_component_identity_map_component_identity_id_seq',
        'path_connector_path_connector_id_seq',
        'path_endpoint_path_endpoint_id_seq',
        'path_path_id_seq',
        'path_segment_path_segment_id_seq',
        'poi_item_poi_item_id_seq',
        'poi_poi_id_seq',
        'ramp_ramp_id_seq',
        'staircase_staircase_id_seq',
        'terminus_terminus_id_seq',
        'traversal_destination_traversal_destination_id_seq',
        'traversal_path_traversal_path_id_seq',
        'zone_connector_zone_connector_id_seq',
        'zone_zone_id_seq'
    ]
    LOOP
        IF has_sequence_privilege('navder_studio_design_rw',
                                  format('design.%I', t), 'USAGE')
           OR has_sequence_privilege('navder_studio_design_rw',
                                     format('design.%I', t), 'SELECT')
           OR has_sequence_privilege('navder_studio_design_rw',
                                     format('design.%I', t), 'UPDATE') THEN
            RAISE EXCEPTION
                'Postflight failed: design_rw retains a privilege on sequence design.%', t;
        END IF;
    END LOOP;
END
$postflight$;

COMMIT;

\echo 'Migration 024 permissions reconciliation completed successfully.'
