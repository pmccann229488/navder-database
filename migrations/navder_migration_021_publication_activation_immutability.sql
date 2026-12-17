-- Navder Studio: publication lifecycle, activation and immutable snapshots
-- Migration: 021
-- Scope: design schema only.
-- No existing data is backfilled or migrated.
-- Apply to navder_migration_test first. Apply this exact file to navder only
-- after the test transaction commits and the verification checks pass.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Complete the version lifecycle timestamp requirements
-- ---------------------------------------------------------------------------

ALTER TABLE design.event_map_version
    ADD CONSTRAINT event_map_version_submission_timestamp_valid
    CHECK (
        status NOT IN ('IN_REVIEW', 'APPROVED', 'PUBLISHED', 'ARCHIVED')
        OR submitted_at IS NOT NULL
    );

-- ---------------------------------------------------------------------------
-- 2. Make the physical-beacon assignment part of the exact map snapshot
-- ---------------------------------------------------------------------------
-- physical_beacon remains Navder-owned hardware inventory. This association
-- binds a physical device to the logical event beacon in one exact version.

ALTER TABLE design.event_beacon_physical
    ADD COLUMN event_map_id bigint,
    ADD COLUMN event_map_version_id bigint;

COMMENT ON COLUMN design.event_beacon_physical.event_map_id IS
    'Event Map owning this physical-beacon assignment. Legacy assignments may remain NULL.';
COMMENT ON COLUMN design.event_beacon_physical.event_map_version_id IS
    'Exact Event Map Version containing the logical event beacon assigned to this physical device.';

ALTER TABLE design.event_beacon_physical
    ADD CONSTRAINT event_beacon_physical_event_map_version_fk
        FOREIGN KEY (event_map_id, event_map_version_id)
        REFERENCES design.event_map_version (event_map_id, event_map_version_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    ADD CONSTRAINT event_beacon_physical_beacon_same_version_fk
        FOREIGN KEY (event_map_version_id, event_beacon_id)
        REFERENCES design.event_beacon (event_map_version_id, event_beacon_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT;

CREATE INDEX event_beacon_physical_event_map_version_idx
    ON design.event_beacon_physical (event_map_id, event_map_version_id);

CREATE TRIGGER event_beacon_physical_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id, event_map_version_id
ON design.event_beacon_physical
FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_relationship();

-- ---------------------------------------------------------------------------
-- 3. Enforce the Event Map Version lifecycle
-- ---------------------------------------------------------------------------

CREATE FUNCTION design.enforce_event_map_version_lifecycle()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    allowed_transition boolean := false;
    lifecycle_fields text[] := ARRAY[
        'status',
        'submitted_at',
        'approved_at',
        'published_at',
        'updated_at'
    ];
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION
            'Event Map Versions are retained; deletion is not permitted'
            USING ERRCODE = 'restrict_violation';
    END IF;

    -- A version's identity and surveyed foundation are fixed at creation.
    IF NEW.event_map_id IS DISTINCT FROM OLD.event_map_id
       OR NEW.base_map_id IS DISTINCT FROM OLD.base_map_id
       OR NEW.base_map_version_id IS DISTINCT FROM OLD.base_map_version_id
       OR NEW.version_number IS DISTINCT FROM OLD.version_number THEN
        RAISE EXCEPTION
            'Event Map Version identity, version number and Base Map Version cannot be changed'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.status = OLD.status THEN
        IF OLD.status <> 'DRAFT'
           AND (to_jsonb(NEW) - ARRAY['updated_at']::text[])
               IS DISTINCT FROM
               (to_jsonb(OLD) - ARRAY['updated_at']::text[]) THEN
            RAISE EXCEPTION
                'Event Map Version % is %, and is locked against modification',
                OLD.event_map_version_id,
                OLD.status
                USING ERRCODE = 'check_violation';
        END IF;

        IF OLD.status = 'DRAFT' THEN
            NEW.submitted_at := NULL;
            NEW.approved_at := NULL;
            NEW.published_at := NULL;
        END IF;
        NEW.updated_at := now();
        RETURN NEW;
    END IF;

    -- A lifecycle transition may change only status and lifecycle timestamps.
    IF (to_jsonb(NEW) - lifecycle_fields)
       IS DISTINCT FROM
       (to_jsonb(OLD) - lifecycle_fields) THEN
        RAISE EXCEPTION
            'Change Event Map Version content while it is DRAFT; submit lifecycle transitions separately'
            USING ERRCODE = 'check_violation';
    END IF;

    allowed_transition :=
        (OLD.status = 'DRAFT' AND NEW.status = 'IN_REVIEW')
        OR (OLD.status = 'IN_REVIEW' AND NEW.status IN ('DRAFT', 'APPROVED'))
        OR (OLD.status = 'APPROVED' AND NEW.status IN ('DRAFT', 'PUBLISHED'))
        OR (OLD.status = 'PUBLISHED' AND NEW.status = 'ARCHIVED');

    IF NOT allowed_transition THEN
        RAISE EXCEPTION
            'Invalid Event Map Version lifecycle transition: % -> %',
            OLD.status,
            NEW.status
            USING ERRCODE = 'check_violation';
    END IF;

    -- The database timestamps each controlled lifecycle transition.
    IF NEW.status = 'IN_REVIEW' THEN
        NEW.submitted_at := now();
        NEW.approved_at := NULL;
        NEW.published_at := NULL;
    ELSIF NEW.status = 'DRAFT' THEN
        NEW.submitted_at := NULL;
        NEW.approved_at := NULL;
        NEW.published_at := NULL;
    ELSIF NEW.status = 'APPROVED' THEN
        IF OLD.submitted_at IS NULL THEN
            RAISE EXCEPTION
                'An Event Map Version must be submitted before approval'
                USING ERRCODE = 'check_violation';
        END IF;
        NEW.submitted_at := OLD.submitted_at;
        NEW.approved_at := now();
        NEW.published_at := NULL;
    ELSIF NEW.status = 'PUBLISHED' THEN
        IF OLD.approved_at IS NULL THEN
            RAISE EXCEPTION
                'An Event Map Version must be approved before publication'
                USING ERRCODE = 'check_violation';
        END IF;
        NEW.submitted_at := OLD.submitted_at;
        NEW.approved_at := OLD.approved_at;
        NEW.published_at := now();
    ELSIF NEW.status = 'ARCHIVED' THEN
        NEW.submitted_at := OLD.submitted_at;
        NEW.approved_at := OLD.approved_at;
        NEW.published_at := OLD.published_at;
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER event_map_version_lifecycle_guard
BEFORE UPDATE OR DELETE
ON design.event_map_version
FOR EACH ROW
EXECUTE FUNCTION design.enforce_event_map_version_lifecycle();

-- ---------------------------------------------------------------------------
-- 4. Freeze all version-owned content after draft authoring
-- ---------------------------------------------------------------------------
-- DRAFT is the only editable state. IN_REVIEW, APPROVED, PUBLISHED and
-- ARCHIVED snapshots are locked. Returning a version to DRAFT is an explicit
-- lifecycle transition before further editing.
--
-- Legacy rows with NULL event_map_version_id are left outside the new model.
-- Newly authored rows are already required to supply version ownership by
-- migrations 018-020.

CREATE FUNCTION design.enforce_event_map_version_content_editable()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    old_version_id bigint;
    new_version_id bigint;
    old_event_map_id bigint;
    new_event_map_id bigint;
    old_component_identity_id bigint;
    new_component_identity_id bigint;
    version_status text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        new_version_id := NEW.event_map_version_id;
        new_event_map_id := NEW.event_map_id;

        IF new_version_id IS NULL THEN
            RETURN NEW;
        END IF;

        SELECT emv.status
          INTO version_status
          FROM design.event_map_version AS emv
         WHERE emv.event_map_version_id = new_version_id
           AND emv.event_map_id = new_event_map_id;

        IF version_status IS DISTINCT FROM 'DRAFT' THEN
            RAISE EXCEPTION
                'New content can only be added to a DRAFT Event Map Version (version %, status %)',
                new_version_id,
                COALESCE(version_status, '<missing>')
                USING ERRCODE = 'check_violation';
        END IF;

        RETURN NEW;
    END IF;

    old_version_id := OLD.event_map_version_id;
    old_event_map_id := OLD.event_map_id;

    IF TG_OP = 'UPDATE' THEN
        new_version_id := NEW.event_map_version_id;
        new_event_map_id := NEW.event_map_id;

        IF old_version_id IS NOT NULL
           AND (
               new_version_id IS DISTINCT FROM old_version_id
               OR new_event_map_id IS DISTINCT FROM old_event_map_id
           ) THEN
            RAISE EXCEPTION
                'An authored record cannot be reassigned to another Event Map or Event Map Version'
                USING ERRCODE = 'check_violation';
        END IF;

        -- Stable logical identity is fixed once assigned to a component row.
        IF (to_jsonb(OLD) ? 'map_component_identity_id')
           AND (to_jsonb(OLD)->>'map_component_identity_id') IS NOT NULL
           AND (to_jsonb(NEW)->>'map_component_identity_id')
               IS DISTINCT FROM
               (to_jsonb(OLD)->>'map_component_identity_id') THEN
            RAISE EXCEPTION
                'A versioned component cannot change its stable map component identity'
                USING ERRCODE = 'check_violation';
        END IF;

        IF old_version_id IS NULL THEN
            IF new_version_id IS NULL THEN
                RETURN NEW;
            END IF;

            SELECT emv.status
              INTO version_status
              FROM design.event_map_version AS emv
             WHERE emv.event_map_version_id = new_version_id
               AND emv.event_map_id = new_event_map_id;

            IF version_status IS DISTINCT FROM 'DRAFT' THEN
                RAISE EXCEPTION
                    'Legacy content can only be attached to a DRAFT Event Map Version'
                    USING ERRCODE = 'check_violation';
            END IF;

            RETURN NEW;
        END IF;
    ELSE
        IF old_version_id IS NULL THEN
            RETURN OLD;
        END IF;
    END IF;

    SELECT emv.status
      INTO version_status
      FROM design.event_map_version AS emv
     WHERE emv.event_map_version_id = old_version_id
       AND emv.event_map_id = old_event_map_id;

    IF version_status IS DISTINCT FROM 'DRAFT' THEN
        RAISE EXCEPTION
            'Event Map Version % is %, so its authored content cannot be changed or deleted',
            old_version_id,
            COALESCE(version_status, '<missing>')
            USING ERRCODE = 'check_violation';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

DO $$
DECLARE
    table_name text;
    versioned_tables text[] := ARRAY[
        'junction',
        'path',
        'path_segment',
        'path_connector',
        'path_endpoint',
        'poi',
        'zone',
        'zone_connector',
        'terminus',
        'poi_path_connector',
        'traversal_destination',
        'traversal_path',
        'ramp',
        'staircase',
        'flight',
        'elevator',
        'escalator',
        'event_beacon',
        'event_beacon_physical',
        'poi_item',
        'offering',
        'offering_availability',
        'offering_item',
        'offering_item_allergen',
        'offering_item_dietary_attribute',
        'queue',
        'queue_source',
        'queue_source_ble'
    ];
BEGIN
    FOREACH table_name IN ARRAY versioned_tables LOOP
        EXECUTE format(
            'CREATE TRIGGER event_map_version_content_guard
             BEFORE INSERT OR UPDATE OR DELETE ON design.%I
             FOR EACH ROW
             EXECUTE FUNCTION design.enforce_event_map_version_content_editable()',
            table_name
        );
    END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Approved Base Map Versions are immutable survey foundations
-- ---------------------------------------------------------------------------

CREATE FUNCTION design.enforce_base_map_version_immutability()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION
            'Base Map Version records are retained; deletion is not permitted'
            USING ERRCODE = 'restrict_violation';
    END IF;

    IF OLD.status <> 'DRAFT' THEN
        RAISE EXCEPTION
            'Base Map Version % is %, and is immutable',
            OLD.base_map_version_id,
            OLD.status
            USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.base_map_id IS DISTINCT FROM OLD.base_map_id
       OR NEW.version_number IS DISTINCT FROM OLD.version_number THEN
        RAISE EXCEPTION
            'Base Map Version ownership and version number cannot be changed'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.status NOT IN ('DRAFT', 'APPROVED', 'ARCHIVED') THEN
        RAISE EXCEPTION
            'Invalid Base Map Version status %',
            NEW.status
            USING ERRCODE = 'check_violation';
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER base_map_version_immutability_guard
BEFORE UPDATE OR DELETE
ON design.base_map_version
FOR EACH ROW
EXECUTE FUNCTION design.enforce_base_map_version_immutability();

-- ---------------------------------------------------------------------------
-- 6. Activation timestamps are controlled by the active-version pointer
-- ---------------------------------------------------------------------------

CREATE FUNCTION design.set_event_map_activation_timestamp()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.active_event_map_version_id IS NULL THEN
            NEW.activated_at := NULL;
        ELSE
            NEW.activated_at := now();
        END IF;
        NEW.updated_at := now();
        RETURN NEW;
    END IF;

    IF NEW.active_event_map_version_id
       IS DISTINCT FROM OLD.active_event_map_version_id THEN
        IF NEW.active_event_map_version_id IS NULL THEN
            NEW.activated_at := NULL;
        ELSE
            NEW.activated_at := now();
        END IF;
        NEW.updated_at := now();
    ELSE
        -- Prevent callers from editing the activation timestamp independently.
        NEW.activated_at := OLD.activated_at;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER event_map_activation_timestamp_guard
BEFORE INSERT OR UPDATE
ON design.event_map
FOR EACH ROW
EXECUTE FUNCTION design.set_event_map_activation_timestamp();

-- ---------------------------------------------------------------------------
-- 7. Stable component identity definitions cannot be rewritten
-- ---------------------------------------------------------------------------

CREATE FUNCTION design.enforce_map_component_identity_stability()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION
            'Stable map component identities are retained; retire them instead of deleting'
            USING ERRCODE = 'restrict_violation';
    END IF;

    IF NEW.event_map_id IS DISTINCT FROM OLD.event_map_id
       OR NEW.component_type IS DISTINCT FROM OLD.component_type
       OR NEW.stable_key IS DISTINCT FROM OLD.stable_key
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION
            'Stable map component identity ownership, type and key cannot be changed'
            USING ERRCODE = 'check_violation';
    END IF;

    IF OLD.retired_at IS NOT NULL
       AND NEW.retired_at IS DISTINCT FROM OLD.retired_at THEN
        RAISE EXCEPTION
            'A retired map component identity cannot be reactivated or have its retirement timestamp changed'
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER map_component_identity_stability_guard
BEFORE UPDATE OR DELETE
ON design.map_component_identity
FOR EACH ROW
EXECUTE FUNCTION design.enforce_map_component_identity_stability();

COMMIT;
