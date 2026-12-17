-- ============================================================================
-- Navder Migration 025
-- Path and Path Segment Direction
--
-- Target database: navder
-- Target schema:   design
--
-- Direction model:
--   design.path.direction:
--     BIDIRECTIONAL  (default)
--     FORWARD_ONLY   (path endpoint_order 1 -> endpoint_order 2)
--     REVERSE_ONLY   (path endpoint_order 2 -> endpoint_order 1)
--
--   design.path_segment.direction:
--     NULL           (inherit the parent path direction)
--     BIDIRECTIONAL
--     FORWARD_ONLY
--     REVERSE_ONLY
--
-- Segment sequence convention:
--   Ascending sequence_no follows path endpoint 1 -> endpoint 2.
--   Descending sequence_no follows path endpoint 2 -> endpoint 1.
--
-- Compatibility rule:
--   A segment may restrict its parent path, but must never broaden it.
--   A BIDIRECTIONAL parent permits any segment value.
--   A FORWARD_ONLY parent permits NULL or FORWARD_ONLY only.
--   A REVERSE_ONLY parent permits NULL or REVERSE_ONLY only.
--
-- This migration:
--   * Does not modify geometry or endpoint records.
--   * Does not modify existing path or segment rows apart from adding the
--     direction columns. Existing paths receive BIDIRECTIONAL by default;
--     existing segments receive NULL and therefore inherit the parent.
--   * Does not alter roles, grants or permissions.
--   * Preserves all existing version ownership/content guard triggers.
--
-- IMPORTANT:
--   The database currently enforces endpoint_order values and uniqueness,
--   but this migration does not require both endpoint rows to exist during
--   authoring. Approval/submission validation must ensure each routable path
--   has endpoint_order 1 and 2, and that segment geometry orientation and
--   sequence are consistent with that endpoint convention.
--
-- Run against a tested backup / test database first.
-- ============================================================================

BEGIN;

-- --------------------------------------------------------------------------
-- 1. Add direction columns.
-- --------------------------------------------------------------------------

ALTER TABLE design.path
    ADD COLUMN IF NOT EXISTS direction text
    NOT NULL DEFAULT 'BIDIRECTIONAL';

ALTER TABLE design.path_segment
    ADD COLUMN IF NOT EXISTS direction text;

-- Refuse to proceed if an existing column has an incompatible definition.
DO $migration$
DECLARE
    v_type text;
    v_not_null boolean;
    v_default text;
BEGIN
    SELECT format_type(a.atttypid, a.atttypmod), a.attnotnull,
           pg_get_expr(d.adbin, d.adrelid)
      INTO v_type, v_not_null, v_default
      FROM pg_attribute a
      LEFT JOIN pg_attrdef d
        ON d.adrelid = a.attrelid AND d.adnum = a.attnum
     WHERE a.attrelid = 'design.path'::regclass
       AND a.attname = 'direction'
       AND NOT a.attisdropped;

    IF v_type IS DISTINCT FROM 'text'
       OR NOT v_not_null
       OR v_default IS NULL
       OR v_default NOT LIKE '%BIDIRECTIONAL%' THEN
        RAISE EXCEPTION
            'design.path.direction exists with an unexpected definition (type %, not_null %, default %)',
            v_type, v_not_null, v_default;
    END IF;

    SELECT format_type(a.atttypid, a.atttypmod), a.attnotnull,
           pg_get_expr(d.adbin, d.adrelid)
      INTO v_type, v_not_null, v_default
      FROM pg_attribute a
      LEFT JOIN pg_attrdef d
        ON d.adrelid = a.attrelid AND d.adnum = a.attnum
     WHERE a.attrelid = 'design.path_segment'::regclass
       AND a.attname = 'direction'
       AND NOT a.attisdropped;

    IF v_type IS DISTINCT FROM 'text' OR v_not_null OR v_default IS NOT NULL THEN
        RAISE EXCEPTION
            'design.path_segment.direction exists with an unexpected definition (type %, not_null %, default %)',
            v_type, v_not_null, v_default;
    END IF;
END;
$migration$;

-- --------------------------------------------------------------------------
-- 2. Constrain the allowed values.
-- --------------------------------------------------------------------------

DO $migration$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM pg_constraint
         WHERE conrelid = 'design.path'::regclass
           AND conname = 'path_direction_ck'
    ) THEN
        ALTER TABLE design.path
            ADD CONSTRAINT path_direction_ck
            CHECK (direction IN ('BIDIRECTIONAL', 'FORWARD_ONLY', 'REVERSE_ONLY'));
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM pg_constraint
         WHERE conrelid = 'design.path_segment'::regclass
           AND conname = 'path_segment_direction_ck'
    ) THEN
        ALTER TABLE design.path_segment
            ADD CONSTRAINT path_segment_direction_ck
            CHECK (
                direction IS NULL
                OR direction IN ('BIDIRECTIONAL', 'FORWARD_ONLY', 'REVERSE_ONLY')
            );
    END IF;
END;
$migration$;

COMMENT ON COLUMN design.path.direction IS
    'Permitted attendee travel direction. FORWARD_ONLY means path endpoint_order 1 to endpoint_order 2; REVERSE_ONLY means endpoint_order 2 to endpoint_order 1.';

COMMENT ON COLUMN design.path_segment.direction IS
    'Optional segment-level travel restriction. NULL inherits the parent path direction. An explicit value must not broaden or contradict the parent path direction. FORWARD follows ascending sequence_no; REVERSE follows descending sequence_no.';

-- --------------------------------------------------------------------------
-- 3. Validate segment direction against its parent path.
--
-- The parent path row is locked FOR UPDATE. This serializes segment direction
-- changes against concurrent changes to the parent path direction.
-- --------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION design.validate_path_segment_direction()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    v_parent_direction text;
BEGIN
    SELECT p.direction
      INTO v_parent_direction
      FROM design.path AS p
     WHERE p.path_id = NEW.path_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Cannot validate direction: parent path % does not exist',
            NEW.path_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    -- NULL means inherit; it cannot broaden the parent.
    IF NEW.direction IS NULL THEN
        RETURN NEW;
    END IF;

    IF v_parent_direction = 'BIDIRECTIONAL' THEN
        -- Any valid segment direction is a restriction or equal permission.
        RETURN NEW;
    ELSIF v_parent_direction = 'FORWARD_ONLY'
          AND NEW.direction = 'FORWARD_ONLY' THEN
        RETURN NEW;
    ELSIF v_parent_direction = 'REVERSE_ONLY'
          AND NEW.direction = 'REVERSE_ONLY' THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION
        'Segment direction % is incompatible with parent path % direction %. A segment may restrict, but must not broaden or contradict, its parent path.',
        NEW.direction, NEW.path_id, v_parent_direction
        USING ERRCODE = 'check_violation';
END;
$function$;

-- --------------------------------------------------------------------------
-- 4. Validate parent path direction against all existing explicit segments.
--
-- A parent cannot be narrowed or reversed if doing so would leave any
-- explicit segment direction incompatible.
-- --------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION design.validate_path_direction_change()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.direction IS NOT DISTINCT FROM OLD.direction THEN
        RETURN NEW;
    END IF;

    IF EXISTS (
        SELECT 1
          FROM design.path_segment AS ps
         WHERE ps.path_id = NEW.path_id
           AND ps.direction IS NOT NULL
           AND NOT (
               NEW.direction = 'BIDIRECTIONAL'
               OR (
                   NEW.direction = 'FORWARD_ONLY'
                   AND ps.direction = 'FORWARD_ONLY'
               )
               OR (
                   NEW.direction = 'REVERSE_ONLY'
                   AND ps.direction = 'REVERSE_ONLY'
               )
           )
    ) THEN
        RAISE EXCEPTION
            'Cannot change path % direction to %: one or more explicit segment directions would become incompatible. Update the segment directions first.',
            NEW.path_id, NEW.direction
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$function$;

-- --------------------------------------------------------------------------
-- 5. Install direction guards.
--
-- The DROP statements only target the migration-owned trigger names, making
-- this section safe to re-run. Existing version ownership/content triggers
-- are not touched.
-- --------------------------------------------------------------------------

DROP TRIGGER IF EXISTS path_segment_direction_compatibility_guard
    ON design.path_segment;

CREATE TRIGGER path_segment_direction_compatibility_guard
BEFORE INSERT OR UPDATE OF path_id, direction
ON design.path_segment
FOR EACH ROW
EXECUTE FUNCTION design.validate_path_segment_direction();

DROP TRIGGER IF EXISTS path_direction_compatibility_guard
    ON design.path;

CREATE TRIGGER path_direction_compatibility_guard
BEFORE UPDATE OF direction
ON design.path
FOR EACH ROW
EXECUTE FUNCTION design.validate_path_direction_change();

COMMIT;

-- ============================================================================
-- POST-MIGRATION VERIFICATION
-- Run these statements after the migration commits.
-- ============================================================================

-- A. Confirm column definitions.
SELECT
    table_schema,
    table_name,
    column_name,
    data_type,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'design'
  AND (
      (table_name = 'path' AND column_name = 'direction')
      OR
      (table_name = 'path_segment' AND column_name = 'direction')
  )
ORDER BY table_name;

-- B. Confirm constraints.
SELECT
    conrelid::regclass AS table_name,
    conname,
    pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid IN (
    'design.path'::regclass,
    'design.path_segment'::regclass
)
AND conname IN ('path_direction_ck', 'path_segment_direction_ck')
ORDER BY table_name, conname;

-- C. Confirm direction triggers.
SELECT
    c.relname AS table_name,
    t.tgname AS trigger_name,
    pg_get_triggerdef(t.oid) AS definition
FROM pg_trigger AS t
JOIN pg_class AS c ON c.oid = t.tgrelid
JOIN pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname = 'design'
  AND t.tgname IN (
      'path_direction_compatibility_guard',
      'path_segment_direction_compatibility_guard'
  )
  AND NOT t.tgisinternal
ORDER BY c.relname, t.tgname;

-- D. Existing path distribution. Existing paths should be BIDIRECTIONAL.
SELECT direction, count(*) AS path_count
FROM design.path
GROUP BY direction
ORDER BY direction;

-- E. Segment distribution. NULL means inherit parent direction.
SELECT direction, count(*) AS segment_count
FROM design.path_segment
GROUP BY direction
ORDER BY direction NULLS FIRST;

-- F. Confirm no incompatible parent/segment pairs exist.
-- This should return zero rows.
SELECT
    p.path_id,
    p.direction AS path_direction,
    ps.path_segment_id,
    ps.sequence_no,
    ps.direction AS segment_direction
FROM design.path AS p
JOIN design.path_segment AS ps
  ON ps.path_id = p.path_id
WHERE ps.direction IS NOT NULL
  AND NOT (
      p.direction = 'BIDIRECTIONAL'
      OR (p.direction = 'FORWARD_ONLY' AND ps.direction = 'FORWARD_ONLY')
      OR (p.direction = 'REVERSE_ONLY' AND ps.direction = 'REVERSE_ONLY')
  )
ORDER BY p.path_id, ps.sequence_no;

-- G. Confirm the existing version/content guard triggers remain installed.
-- Review the result; this migration must not remove or replace them.
SELECT
    c.relname AS table_name,
    t.tgname AS trigger_name,
    pg_get_triggerdef(t.oid) AS definition
FROM pg_trigger AS t
JOIN pg_class AS c ON c.oid = t.tgrelid
JOIN pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname = 'design'
  AND c.relname IN ('path', 'path_endpoint', 'path_segment')
  AND NOT t.tgisinternal
ORDER BY c.relname, t.tgname;

-- ============================================================================
-- BEHAVIOURAL TEST PLAN (run in a disposable test transaction/database)
--
-- 1. Insert a BIDIRECTIONAL path and confirm its default direction.
-- 2. Insert a segment with NULL direction: succeeds (inherits).
-- 3. Insert a BIDIRECTIONAL path segment with explicit BIDIRECTIONAL,
--    FORWARD_ONLY and REVERSE_ONLY directions: all succeed.
-- 4. Set parent path FORWARD_ONLY:
--      - Existing NULL and FORWARD_ONLY segments remain valid.
--      - Existing BIDIRECTIONAL or REVERSE_ONLY segments cause rejection.
-- 5. On a FORWARD_ONLY parent:
--      - Insert/update segment to NULL: succeeds.
--      - Insert/update segment to FORWARD_ONLY: succeeds.
--      - Insert/update segment to BIDIRECTIONAL: rejected.
--      - Insert/update segment to REVERSE_ONLY: rejected.
-- 6. Repeat symmetrically for a REVERSE_ONLY parent.
-- 7. Confirm an incompatible parent direction change is rejected.
-- 8. Confirm geometry, endpoints, sequence_no, and existing version guards
--    remain unchanged.
--
-- This migration does not itself test endpoint completeness or geometric
-- continuity/orientation. Those belong in Event Map submission/approval
-- validation and must be addressed before routing data is published.
-- ============================================================================
