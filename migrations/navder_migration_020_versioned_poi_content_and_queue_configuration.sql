-- Navder Studio: version POI content and queue configuration with the Event Map
-- Migration: 020
-- Scope: design schema only.
-- Existing rows are intentionally not backfilled. Legacy rows retain NULL
-- Event Map ownership. New/changed authored rows must provide ownership.
-- Apply to navder_migration_test first; apply the identical file to navder only
-- after the test migration commits successfully.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Add Event Map Version ownership to POI content and queue configuration
-- ---------------------------------------------------------------------------
-- These records are authored as part of the Event Map snapshot, but are not
-- spatial map components and therefore do not receive map_component_identity.

ALTER TABLE design.poi_item
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.offering
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.offering_availability
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.offering_item
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.offering_item_allergen
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.offering_item_dietary_attribute
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.queue
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.queue_source
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

ALTER TABLE design.queue_source_ble
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

COMMENT ON COLUMN design.poi_item.event_map_version_id IS
    'Event Map Version containing this POI-specific authored content record.';
COMMENT ON COLUMN design.offering.event_map_version_id IS
    'Event Map Version containing this POI offering.';
COMMENT ON COLUMN design.offering_availability.event_map_version_id IS
    'Event Map Version containing this offering availability rule.';
COMMENT ON COLUMN design.offering_item.event_map_version_id IS
    'Event Map Version containing this offering item.';
COMMENT ON COLUMN design.offering_item_allergen.event_map_version_id IS
    'Event Map Version containing this offering-item/allergen association.';
COMMENT ON COLUMN design.offering_item_dietary_attribute.event_map_version_id IS
    'Event Map Version containing this offering-item/dietary-attribute association.';
COMMENT ON COLUMN design.queue.event_map_version_id IS
    'Event Map Version containing this authored queue and its POI association.';
COMMENT ON COLUMN design.queue_source.event_map_version_id IS
    'Event Map Version containing this queue source configuration.';
COMMENT ON COLUMN design.queue_source_ble.event_map_version_id IS
    'Event Map Version containing this queue-source/logical-beacon association.';

-- ---------------------------------------------------------------------------
-- 2. Composite keys for exact version-scoped references
-- ---------------------------------------------------------------------------

ALTER TABLE design.poi_item
    ADD CONSTRAINT poi_item_version_record_uq
        UNIQUE (event_map_version_id, poi_item_id);

ALTER TABLE design.offering
    ADD CONSTRAINT offering_version_record_uq
        UNIQUE (event_map_version_id, offering_id);

ALTER TABLE design.offering_availability
    ADD CONSTRAINT offering_availability_version_record_uq
        UNIQUE (event_map_version_id, offering_availability_id);

ALTER TABLE design.offering_item
    ADD CONSTRAINT offering_item_version_record_uq
        UNIQUE (event_map_version_id, offering_item_id);

ALTER TABLE design.queue
    ADD CONSTRAINT queue_version_record_uq
        UNIQUE (event_map_version_id, queue_id);

ALTER TABLE design.queue_source
    ADD CONSTRAINT queue_source_version_record_uq
        UNIQUE (event_map_version_id, queue_source_id);

ALTER TABLE design.queue_source_ble
    ADD CONSTRAINT queue_source_ble_version_record_uq
        UNIQUE (event_map_version_id, queue_source_ble_id);

-- ---------------------------------------------------------------------------
-- 3. Require Event Map ownership for new authored rows
-- ---------------------------------------------------------------------------
-- The shared trigger function was introduced in migration 018. It checks that
-- both event_map_id and event_map_version_id are supplied. The composite FK
-- constraints below prove that the pair belongs together.

CREATE TRIGGER poi_item_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.poi_item FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER offering_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.offering FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER offering_availability_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.offering_availability FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER offering_item_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.offering_item FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER offering_item_allergen_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.offering_item_allergen FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER offering_item_dietary_attribute_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.offering_item_dietary_attribute FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER queue_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.queue FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER queue_source_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.queue_source FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

CREATE TRIGGER queue_source_ble_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.queue_source_ble FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

-- ---------------------------------------------------------------------------
-- 4. Bind every authored row to one exact Event Map Version
-- ---------------------------------------------------------------------------

ALTER TABLE design.poi_item
    ADD CONSTRAINT poi_item_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT poi_item_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.offering
    ADD CONSTRAINT offering_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT offering_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.offering_availability
    ADD CONSTRAINT offering_availability_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT offering_availability_offering_same_version_fk
        FOREIGN KEY (event_map_version_id, offering_id)
        REFERENCES design.offering (event_map_version_id, offering_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.offering_item
    ADD CONSTRAINT offering_item_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT offering_item_offering_same_version_fk
        FOREIGN KEY (event_map_version_id, offering_id)
        REFERENCES design.offering (event_map_version_id, offering_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.offering_item_allergen
    ADD CONSTRAINT offering_item_allergen_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT offering_item_allergen_item_same_version_fk
        FOREIGN KEY (event_map_version_id, offering_item_id)
        REFERENCES design.offering_item (event_map_version_id, offering_item_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.offering_item_dietary_attribute
    ADD CONSTRAINT offering_item_dietary_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT offering_item_dietary_item_same_version_fk
        FOREIGN KEY (event_map_version_id, offering_item_id)
        REFERENCES design.offering_item (event_map_version_id, offering_item_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.queue
    ADD CONSTRAINT queue_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT queue_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT queue_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.queue_source
    ADD CONSTRAINT queue_source_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT queue_source_queue_same_version_fk
        FOREIGN KEY (event_map_version_id, queue_id)
        REFERENCES design.queue (event_map_version_id, queue_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.queue_source_ble
    ADD CONSTRAINT queue_source_ble_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT queue_source_ble_source_same_version_fk
        FOREIGN KEY (event_map_version_id, queue_source_id)
        REFERENCES design.queue_source (event_map_version_id, queue_source_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT queue_source_ble_beacon_same_version_fk
        FOREIGN KEY (event_map_version_id, event_beacon_id)
        REFERENCES design.event_beacon (event_map_version_id, event_beacon_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 5. Version-scoped indexes for authoring and validation
-- ---------------------------------------------------------------------------

CREATE INDEX poi_item_event_map_version_idx
    ON design.poi_item (event_map_id, event_map_version_id);
CREATE INDEX offering_event_map_version_idx
    ON design.offering (event_map_id, event_map_version_id);
CREATE INDEX offering_availability_event_map_version_idx
    ON design.offering_availability (event_map_id, event_map_version_id);
CREATE INDEX offering_item_event_map_version_idx
    ON design.offering_item (event_map_id, event_map_version_id);
CREATE INDEX offering_item_allergen_event_map_version_idx
    ON design.offering_item_allergen (event_map_id, event_map_version_id);
CREATE INDEX offering_item_dietary_event_map_version_idx
    ON design.offering_item_dietary_attribute (event_map_id, event_map_version_id);
CREATE INDEX queue_event_map_version_idx
    ON design.queue (event_map_id, event_map_version_id);
CREATE INDEX queue_source_event_map_version_idx
    ON design.queue_source (event_map_id, event_map_version_id);
CREATE INDEX queue_source_ble_event_map_version_idx
    ON design.queue_source_ble (event_map_id, event_map_version_id);

-- Event days and item_sequence remain event-level scheduling structures.
-- item_sequence continues to reference a specific poi_item_id record; it does
-- not dynamically resolve to another POI item in a later Event Map Version.
-- queue_wait_time and path_segment_congestion remain telemetry/measurement
-- tables and are deliberately not made part of the authored map snapshot.

COMMIT;
