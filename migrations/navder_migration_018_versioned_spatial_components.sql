-- Navder Studio: attach the core spatial authoring components to Event Map Versions
-- Migration: 018
-- Scope: design schema only.
-- Existing rows are intentionally not backfilled. Legacy rows retain NULL
-- authoring-version ownership; all new component rows must be version-owned.
-- Apply to navder_migration_test first, verify, then apply this exact file to navder.

BEGIN;

-- The composite key lets component rows prove that their Event Map and
-- Event Map Version belong together.
ALTER TABLE design.event_map
    ADD CONSTRAINT event_map_event_and_id_unique
    UNIQUE (event_id, event_map_id);

-- ---------------------------------------------------------------------------
-- 1. Add version ownership and stable logical identity to authored components
-- ---------------------------------------------------------------------------

ALTER TABLE design.junction
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.path
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.path_segment
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.path_connector
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.path_endpoint
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.poi
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.zone
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.zone_connector
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

ALTER TABLE design.terminus
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint,
    ADD COLUMN map_component_identity_id bigint;

-- The POI-to-path-connector association is a version-owned relationship,
-- rather than an independently identified map component.
ALTER TABLE design.poi_path_connector
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

COMMENT ON COLUMN design.junction.event_map_version_id IS 'Event Map Version containing this authored junction. NULL is retained only for pre-Studio legacy rows; new rows must provide it.';
COMMENT ON COLUMN design.path.event_map_version_id IS 'Event Map Version containing this authored path. NULL is retained only for pre-Studio legacy rows; new rows must provide it.';
COMMENT ON COLUMN design.path_segment.event_map_version_id IS 'Event Map Version containing this authored path segment. Each version receives its own path-segment row.';
COMMENT ON COLUMN design.path_connector.event_map_version_id IS 'Event Map Version containing this authored path connector.';
COMMENT ON COLUMN design.path_endpoint.event_map_version_id IS 'Event Map Version containing this authored path endpoint relationship.';
COMMENT ON COLUMN design.poi.event_map_version_id IS 'Event Map Version containing this authored POI.';
COMMENT ON COLUMN design.zone.event_map_version_id IS 'Event Map Version containing this authored zone.';
COMMENT ON COLUMN design.zone_connector.event_map_version_id IS 'Event Map Version containing this authored zone connector.';
COMMENT ON COLUMN design.terminus.event_map_version_id IS 'Event Map Version containing this authored terminus.';
COMMENT ON COLUMN design.poi_path_connector.event_map_version_id IS 'Event Map Version containing this POI-to-path-connector association.';

-- ---------------------------------------------------------------------------
-- 2. Composite unique keys used to enforce same-version relationships
-- ---------------------------------------------------------------------------

ALTER TABLE design.junction
    ADD CONSTRAINT junction_version_component_uq UNIQUE (event_map_version_id, junction_id);
ALTER TABLE design.path
    ADD CONSTRAINT path_version_component_uq UNIQUE (event_map_version_id, path_id);
ALTER TABLE design.path_segment
    ADD CONSTRAINT path_segment_version_component_uq UNIQUE (event_map_version_id, path_segment_id);
ALTER TABLE design.path_connector
    ADD CONSTRAINT path_connector_version_component_uq UNIQUE (event_map_version_id, path_connector_id);
ALTER TABLE design.path_endpoint
    ADD CONSTRAINT path_endpoint_version_component_uq UNIQUE (event_map_version_id, path_endpoint_id);
ALTER TABLE design.poi
    ADD CONSTRAINT poi_version_component_uq UNIQUE (event_map_version_id, poi_id);
ALTER TABLE design.zone
    ADD CONSTRAINT zone_version_component_uq UNIQUE (event_map_version_id, zone_id);
ALTER TABLE design.zone_connector
    ADD CONSTRAINT zone_connector_version_component_uq UNIQUE (event_map_version_id, zone_connector_id);
ALTER TABLE design.terminus
    ADD CONSTRAINT terminus_version_component_uq UNIQUE (event_map_version_id, terminus_id);

-- ---------------------------------------------------------------------------
-- 3. Ensure each component's map/version/identity ownership is valid
-- ---------------------------------------------------------------------------

CREATE FUNCTION design.enforce_versioned_map_component()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    actual_component_type text;
BEGIN
    IF NEW.event_map_id IS NULL
       OR NEW.event_map_version_id IS NULL
       OR NEW.map_component_identity_id IS NULL THEN
        RAISE EXCEPTION
            'New % records require event_map_id, event_map_version_id and map_component_identity_id',
            TG_TABLE_NAME
            USING ERRCODE = 'not_null_violation';
    END IF;

    SELECT mci.component_type
      INTO actual_component_type
      FROM design.map_component_identity AS mci
     WHERE mci.event_map_id = NEW.event_map_id
       AND mci.map_component_identity_id = NEW.map_component_identity_id;

    IF actual_component_type IS DISTINCT FROM TG_ARGV[0] THEN
        RAISE EXCEPTION
            'Component identity % for Event Map % must have component_type %, found %',
            NEW.map_component_identity_id,
            NEW.event_map_id,
            TG_ARGV[0],
            COALESCE(actual_component_type, '<missing>')
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION design.enforce_versioned_map_relationship()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.event_map_id IS NULL OR NEW.event_map_version_id IS NULL THEN
        RAISE EXCEPTION
            'New % records require event_map_id and event_map_version_id',
            TG_TABLE_NAME
            USING ERRCODE = 'not_null_violation';
    END IF;

    RETURN NEW;
END;
$$;

-- A legacy row whose three new ownership columns remain NULL can still be
-- updated without being backfilled. Any new row, or any attempt to assign
-- ownership, must satisfy the new model.
CREATE TRIGGER junction_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.junction FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('JUNCTION');

CREATE TRIGGER path_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.path FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('PATH');

CREATE TRIGGER path_segment_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.path_segment FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('PATH_SEGMENT');

CREATE TRIGGER path_connector_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.path_connector FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('PATH_CONNECTOR');

CREATE TRIGGER path_endpoint_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.path_endpoint FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('PATH_ENDPOINT');

CREATE TRIGGER poi_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.poi FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('POI');

CREATE TRIGGER zone_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.zone FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('ZONE');

CREATE TRIGGER zone_connector_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.zone_connector FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('ZONE_CONNECTOR');

CREATE TRIGGER terminus_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id, map_component_identity_id
ON design.terminus FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('TERMINUS');

CREATE TRIGGER poi_path_connector_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.poi_path_connector FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

-- ---------------------------------------------------------------------------
-- 4. Foreign keys: component belongs to its Event Map Version and identity
-- ---------------------------------------------------------------------------

ALTER TABLE design.junction
    ADD CONSTRAINT junction_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT junction_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT junction_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path
    ADD CONSTRAINT path_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path_segment
    ADD CONSTRAINT path_segment_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_segment_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path_connector
    ADD CONSTRAINT path_connector_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_connector_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path_endpoint
    ADD CONSTRAINT path_endpoint_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_endpoint_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.poi
    ADD CONSTRAINT poi_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT poi_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT poi_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.zone
    ADD CONSTRAINT zone_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT zone_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT zone_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.zone_connector
    ADD CONSTRAINT zone_connector_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT zone_connector_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.terminus
    ADD CONSTRAINT terminus_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT terminus_component_identity_fk
        FOREIGN KEY (event_map_id, map_component_identity_id)
        REFERENCES design.map_component_identity (event_map_id, map_component_identity_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT terminus_event_map_event_fk
        FOREIGN KEY (event_id, event_map_id)
        REFERENCES design.event_map (event_id, event_map_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.poi_path_connector
    ADD CONSTRAINT poi_path_connector_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 5. Enforce that all spatial relationships stay inside one Event Map Version
-- ---------------------------------------------------------------------------

ALTER TABLE design.path_segment
    ADD CONSTRAINT path_segment_path_same_version_fk
        FOREIGN KEY (event_map_version_id, path_id)
        REFERENCES design.path (event_map_version_id, path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path_connector
    ADD CONSTRAINT path_connector_path_same_version_fk
        FOREIGN KEY (event_map_version_id, path_id)
        REFERENCES design.path (event_map_version_id, path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.path_endpoint
    ADD CONSTRAINT path_endpoint_path_same_version_fk
        FOREIGN KEY (event_map_version_id, path_id)
        REFERENCES design.path (event_map_version_id, path_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_endpoint_junction_same_version_fk
        FOREIGN KEY (event_map_version_id, junction_id)
        REFERENCES design.junction (event_map_version_id, junction_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_endpoint_zone_connector_same_version_fk
        FOREIGN KEY (event_map_version_id, zone_connector_id)
        REFERENCES design.zone_connector (event_map_version_id, zone_connector_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT path_endpoint_terminus_same_version_fk
        FOREIGN KEY (event_map_version_id, terminus_id)
        REFERENCES design.terminus (event_map_version_id, terminus_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.zone_connector
    ADD CONSTRAINT zone_connector_zone_same_version_fk
        FOREIGN KEY (event_map_version_id, zone_id)
        REFERENCES design.zone (event_map_version_id, zone_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

ALTER TABLE design.poi_path_connector
    ADD CONSTRAINT poi_path_connector_poi_same_version_fk
        FOREIGN KEY (event_map_version_id, poi_id)
        REFERENCES design.poi (event_map_version_id, poi_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT poi_path_connector_connector_same_version_fk
        FOREIGN KEY (event_map_version_id, path_connector_id)
        REFERENCES design.path_connector (event_map_version_id, path_connector_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

-- Helpful lookup indexes for Studio's version-scoped component queries.
CREATE INDEX junction_event_map_version_idx ON design.junction (event_map_id, event_map_version_id);
CREATE INDEX path_event_map_version_idx ON design.path (event_map_id, event_map_version_id);
CREATE INDEX path_segment_event_map_version_idx ON design.path_segment (event_map_id, event_map_version_id);
CREATE INDEX path_connector_event_map_version_idx ON design.path_connector (event_map_id, event_map_version_id);
CREATE INDEX path_endpoint_event_map_version_idx ON design.path_endpoint (event_map_id, event_map_version_id);
CREATE INDEX poi_event_map_version_idx ON design.poi (event_map_id, event_map_version_id);
CREATE INDEX zone_event_map_version_idx ON design.zone (event_map_id, event_map_version_id);
CREATE INDEX zone_connector_event_map_version_idx ON design.zone_connector (event_map_id, event_map_version_id);
CREATE INDEX terminus_event_map_version_idx ON design.terminus (event_map_id, event_map_version_id);
CREATE INDEX poi_path_connector_event_map_version_idx ON design.poi_path_connector (event_map_id, event_map_version_id);

COMMIT;
