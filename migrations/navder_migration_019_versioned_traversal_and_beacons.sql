-- Navder Studio: version traversal infrastructure and logical beacon placements
-- Migration: 019
-- Scope: design schema only.
-- Existing rows are intentionally not backfilled. Existing physical beacon
-- inventory and physical assignment records remain distinct from authored map
-- components. Apply to navder_migration_test first, then the same file to navder.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Add Event Map Version ownership and stable logical identity
-- ---------------------------------------------------------------------------

ALTER TABLE design.traversal_destination
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.traversal_path
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.ramp
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.staircase
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.flight
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.elevator
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.escalator
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.event_beacon
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

COMMENT ON COLUMN design.traversal_destination.event_map_version_id IS
    'Event Map Version containing this authored traversal destination. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.traversal_path.event_map_version_id IS
    'Event Map Version containing this authored traversal path. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.ramp.event_map_version_id IS
    'Event Map Version containing this authored ramp. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.staircase.event_map_version_id IS
    'Event Map Version containing this authored staircase. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.flight.event_map_version_id IS
    'Event Map Version containing this authored staircase flight. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.elevator.event_map_version_id IS
    'Event Map Version containing this authored elevator. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.escalator.event_map_version_id IS
    'Event Map Version containing this authored escalator. Existing legacy rows may remain NULL.';
COMMENT ON COLUMN design.event_beacon.event_map_version_id IS
    'Event Map Version containing this logical beacon placement. Physical beacon hardware inventory is maintained separately.';

-- ---------------------------------------------------------------------------
-- 2. Composite unique keys for version-scoped relationships
-- ---------------------------------------------------------------------------

ALTER TABLE design.traversal_destination
    ADD CONSTRAINT traversal_destination_version_component_uq
        UNIQUE (event_map_version_id, traversal_destination_id);

ALTER TABLE design.traversal_path
    ADD CONSTRAINT traversal_path_version_component_uq
        UNIQUE (event_map_version_id, traversal_path_id);

ALTER TABLE design.ramp
    ADD CONSTRAINT ramp_version_component_uq
        UNIQUE (event_map_version_id, ramp_id);

ALTER TABLE design.staircase
    ADD CONSTRAINT staircase_version_component_uq
        UNIQUE (event_map_version_id, staircase_id);

ALTER TABLE design.flight
    ADD CONSTRAINT flight_version_component_uq
        UNIQUE (event_map_version_id, flight_id);

ALTER TABLE design.elevator
    ADD CONSTRAINT elevator_version_component_uq
        UNIQUE (event_map_version_id, elevator_id);

ALTER TABLE design.escalator
    ADD CONSTRAINT escalator_version_component_uq
        UNIQUE (event_map_version_id, escalator_id);

ALTER TABLE design.event_beacon
    ADD CONSTRAINT event_beacon_version_component_uq
        UNIQUE (event_map_version_id, event_beacon_id);

-- ---------------------------------------------------------------------------
-- 3. Require valid Event Map Version and identity for newly authored records
--    Reuse the component ownership trigger function introduced in migration 018.
-- ---------------------------------------------------------------------------

CREATE TRIGGER traversal_destination_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.traversal_destination FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('TRAVERSAL_DESTINATION');

CREATE TRIGGER traversal_path_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.traversal_path FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('TRAVERSAL_PATH');

CREATE TRIGGER ramp_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.ramp FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('RAMP');

CREATE TRIGGER staircase_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.staircase FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('STAIRCASE');

CREATE TRIGGER flight_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.flight FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('FLIGHT');

CREATE TRIGGER elevator_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.elevator FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('ELEVATOR');

CREATE TRIGGER escalator_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.escalator FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('ESCALATOR');

CREATE TRIGGER event_beacon_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.event_beacon FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('EVENT_BEACON');

-- ---------------------------------------------------------------------------
-- 4. Bind each component to its Event Map Version and stable identity
-- ---------------------------------------------------------------------------

ALTER TABLE design.traversal_destination
    ADD CONSTRAINT traversal_destination_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT traversal_destination_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.traversal_path
    ADD CONSTRAINT traversal_path_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT traversal_path_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.ramp
    ADD CONSTRAINT ramp_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT ramp_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.staircase
    ADD CONSTRAINT staircase_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT staircase_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.flight
    ADD CONSTRAINT flight_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT flight_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.elevator
    ADD CONSTRAINT elevator_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT elevator_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.escalator
    ADD CONSTRAINT escalator_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT escalator_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.event_beacon
    ADD CONSTRAINT event_beacon_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT event_beacon_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT event_beacon_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 5. Enforce same-version relationships throughout traversal structures
-- ---------------------------------------------------------------------------

ALTER TABLE design.traversal_destination
    ADD CONSTRAINT traversal_destination_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.traversal_path
    ADD CONSTRAINT traversal_path_connector_same_version_fk
        FOREIGN KEY (event_map_version_id, path_connector_id)
        REFERENCES design.path_connector (event_map_version_id, path_connector_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT traversal_path_destination_same_version_fk
        FOREIGN KEY (event_map_version_id, traversal_destination_id)
        REFERENCES design.traversal_destination (event_map_version_id, traversal_destination_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.ramp
    ADD CONSTRAINT ramp_traversal_path_same_version_fk
        FOREIGN KEY (event_map_version_id, traversal_path_id)
        REFERENCES design.traversal_path (event_map_version_id, traversal_path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.staircase
    ADD CONSTRAINT staircase_traversal_path_same_version_fk
        FOREIGN KEY (event_map_version_id, traversal_path_id)
        REFERENCES design.traversal_path (event_map_version_id, traversal_path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.flight
    ADD CONSTRAINT flight_staircase_same_version_fk
        FOREIGN KEY (event_map_version_id, staircase_id)
        REFERENCES design.staircase (event_map_version_id, staircase_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.elevator
    ADD CONSTRAINT elevator_traversal_path_same_version_fk
        FOREIGN KEY (event_map_version_id, traversal_path_id)
        REFERENCES design.traversal_path (event_map_version_id, traversal_path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.escalator
    ADD CONSTRAINT escalator_traversal_path_same_version_fk
        FOREIGN KEY (event_map_version_id, traversal_path_id)
        REFERENCES design.traversal_path (event_map_version_id, traversal_path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.event_beacon
    ADD CONSTRAINT event_beacon_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 6. Version-scoped indexes for Studio authoring and validation queries
-- ---------------------------------------------------------------------------

CREATE INDEX traversal_destination_event_map_version_idx
    ON design.traversal_destination (event_map_id, event_map_version_id);
CREATE INDEX traversal_path_event_map_version_idx
    ON design.traversal_path (event_map_id, event_map_version_id);
CREATE INDEX ramp_event_map_version_idx
    ON design.ramp (event_map_id, event_map_version_id);
CREATE INDEX staircase_event_map_version_idx
    ON design.staircase (event_map_id, event_map_version_id);
CREATE INDEX flight_event_map_version_idx
    ON design.flight (event_map_id, event_map_version_id);
CREATE INDEX elevator_event_map_version_idx
    ON design.elevator (event_map_id, event_map_version_id);
CREATE INDEX escalator_event_map_version_idx
    ON design.escalator (event_map_id, event_map_version_id);
CREATE INDEX event_beacon_event_map_version_idx
    ON design.event_beacon (event_map_id, event_map_version_id);

COMMENT ON TABLE design.physical_beacon IS
    'Navder-managed physical beacon hardware inventory. Hardware identity is not versioned with Event Map authoring.';
COMMENT ON TABLE design.event_beacon_physical IS
    'Assignment of physical beacon hardware to a specific logical event beacon placement record. The assignment points to the exact authored placement record.';

COMMIT;
