/*
Navder production migration — Routing Path + Accessibility schema and roles
Release: Routing Path + Accessibility v0.9 DDL with v0.10 security hardening
Target database: navder ONLY

IMPORTANT:
- Take and verify a full PostgreSQL backup before running this file.
- Run as a PostgreSQL superuser against the production database `navder`.
- Execute with psql -X -v ON_ERROR_STOP=1 -1 so every change is one transaction.
- This is a one-time migration. It deliberately aborts if any of the seven target
  tables already exist, if the required Zone Connector key already exists, or if
  the production baseline/roles differ from the reviewed assumptions.
- The required production roles already exist; this file verifies their attributes
  and membership boundary, then applies the reviewed ownership and grants. It does
  not create duplicate roles or alter role passwords.
- It does not migrate or rewrite existing event data and does not seed criterion
  catalogue rows. No criterion codes were approved as migration seed data.
- It does not implement Studio API endpoints or Routing Path Refresh Validation.
- Do not run this file against navder_migration_test or any other database.

The script creates the seven design tables, supporting constraints/indexes/
triggers/functions, hardens the seven SECURITY DEFINER functions, assigns their
ownership to the existing NOLOGIN executor role, and grants the Studio design
role the approved table/function privileges.
*/
\set ON_ERROR_STOP on

DO $production_preflight$
DECLARE
  v_is_superuser boolean;
  v_executor record;
  v_studio record;
  v_missing_roles text;
  v_existing_tables text;
  v_duplicate_connectors boolean;
  v_component_guard text;
BEGIN
  IF current_database() <> 'navder' THEN
    RAISE EXCEPTION 'Production migration is restricted to database navder; current database is %', current_database();
  END IF;
  IF current_setting('server_version_num')::integer < 180000 THEN
    RAISE EXCEPTION 'This migration was reviewed against PostgreSQL 18; server version is %', current_setting('server_version');
  END IF;

  SELECT rolsuper INTO v_is_superuser FROM pg_roles WHERE rolname = current_user;
  IF NOT COALESCE(v_is_superuser, false) THEN
    RAISE EXCEPTION 'Run this migration as a PostgreSQL superuser so function ownership can be transferred safely';
  END IF;

  SELECT string_agg(r.role_name, ', ' ORDER BY r.role_name)
    INTO v_missing_roles
  FROM (VALUES
    ('navder_studio_approval_executor'),
    ('navder_studio_design_rw'),
    ('navder_studio_control'),
    ('navder_geospatial_admin_rw'),
    ('navder_asset_pipeline_rw')
  ) AS r(role_name)
  WHERE NOT EXISTS (SELECT 1 FROM pg_roles p WHERE p.rolname = r.role_name);
  IF v_missing_roles IS NOT NULL THEN
    RAISE EXCEPTION 'Required production roles are missing: %', v_missing_roles;
  END IF;

  SELECT * INTO v_executor FROM pg_roles WHERE rolname = 'navder_studio_approval_executor';
  IF v_executor.rolcanlogin OR v_executor.rolsuper OR v_executor.rolcreaterole
     OR v_executor.rolcreatedb OR v_executor.rolreplication OR v_executor.rolbypassrls THEN
    RAISE EXCEPTION 'navder_studio_approval_executor must remain NOLOGIN, non-superuser and without elevated role attributes';
  END IF;

  SELECT * INTO v_studio FROM pg_roles WHERE rolname = 'navder_studio_design_rw';
  IF NOT v_studio.rolcanlogin OR v_studio.rolsuper THEN
    RAISE EXCEPTION 'navder_studio_design_rw must be a LOGIN, non-superuser role';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_auth_members m
    JOIN pg_roles member_role ON member_role.oid = m.member
    JOIN pg_roles granted_role ON granted_role.oid = m.roleid
    WHERE member_role.rolname IN ('navder_studio_design_rw','navder_studio_approval_executor')
       OR granted_role.rolname IN ('navder_studio_design_rw','navder_studio_approval_executor')
  ) THEN
    RAISE EXCEPTION 'Unexpected role membership involving navder_studio_design_rw or navder_studio_approval_executor; review memberships before migration';
  END IF;

  IF to_regclass('design.event_map') IS NULL
     OR to_regclass('design.event_map_version') IS NULL
     OR to_regclass('design.zone') IS NULL
     OR to_regclass('design.zone_connector') IS NULL
     OR to_regclass('design.terminus') IS NULL
     OR to_regclass('design.junction') IS NULL
     OR to_regclass('design.path') IS NULL
     OR to_regclass('design.asset') IS NULL
     OR to_regclass('design.map_component_identity') IS NULL THEN
    RAISE EXCEPTION 'One or more required baseline design tables are missing; production schema does not match the reviewed baseline';
  END IF;

  IF to_regprocedure('design.enforce_versioned_map_component()') IS NULL THEN
    RAISE EXCEPTION 'Required design.enforce_versioned_map_component() function is missing';
  END IF;
  SELECT pg_get_functiondef('design.enforce_versioned_map_component()'::regprocedure)
    INTO v_component_guard;
  IF position('TG_ARGV[0]' IN v_component_guard) = 0
     OR position('design.map_component_identity' IN v_component_guard) = 0 THEN
    RAISE EXCEPTION 'Existing versioned-component guard differs from reviewed baseline';
  END IF;

  SELECT string_agg(x.table_name, ', ' ORDER BY x.table_name)
    INTO v_existing_tables
  FROM (VALUES
    ('routing_path'),
    ('routing_path_path'),
    ('routing_path_brand_asset'),
    ('accessibility_criterion'),
    ('routing_path_accessibility_assessment'),
    ('routing_path_accessibility_result'),
    ('routing_path_accessibility_evidence')
  ) AS x(table_name)
  WHERE to_regclass('design.' || x.table_name) IS NOT NULL;
  IF v_existing_tables IS NOT NULL THEN
    RAISE EXCEPTION 'One-time migration aborted: target tables already exist: %', v_existing_tables;
  END IF;

  IF to_regprocedure('design.guard_routing_path_content_editable()') IS NOT NULL
     OR to_regprocedure('design.enforce_event_map_version_content_editable_by_version()') IS NOT NULL
     OR to_regprocedure('design.guard_accessibility_criterion_version()') IS NOT NULL
     OR to_regprocedure('design.lock_accessibility_criterion_catalogue_for_write()') IS NOT NULL
     OR to_regprocedure('design.guard_routing_path_accessibility_assessment()') IS NOT NULL
     OR to_regprocedure('design.supersede_replaced_accessibility_assessment()') IS NOT NULL
     OR to_regprocedure('design.guard_routing_path_accessibility_result()') IS NOT NULL
     OR to_regprocedure('design.guard_routing_path_accessibility_evidence()') IS NOT NULL
     OR to_regprocedure('design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)') IS NOT NULL
     OR to_regprocedure('design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)') IS NOT NULL
     OR to_regprocedure('design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'One or more Routing Path/Accessibility functions already exist; inspect production before proceeding';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'design.zone_connector'::regclass
      AND conname = 'zone_connector_version_zone_connector_uq'
  ) THEN
    RAISE EXCEPTION 'zone_connector_version_zone_connector_uq already exists; inspect the database instead of rerunning this migration';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM design.zone_connector
    GROUP BY event_map_version_id, zone_id, zone_connector_id
    HAVING count(*) > 1
  ) INTO v_duplicate_connectors;
  IF v_duplicate_connectors THEN
    RAISE EXCEPTION 'Duplicate (event_map_version_id, zone_id, zone_connector_id) rows exist in design.zone_connector; migration stopped';
  END IF;
END;
$production_preflight$;

-- Same-version, same-zone FK target for Routing Path start/end connectors.
ALTER TABLE design.zone_connector
  ADD CONSTRAINT zone_connector_version_zone_connector_uq
  UNIQUE (event_map_version_id, zone_id, zone_connector_id);

CREATE TABLE design.routing_path (
  routing_path_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  event_map_id bigint NOT NULL,
  event_map_version_id bigint NOT NULL,
  zone_id bigint NOT NULL,
  map_component_identity_id bigint NOT NULL,
  name text NOT NULL,
  description text,
  display_colour text NOT NULL,
  start_zone_connector_id bigint NOT NULL,
  endpoint_kind text NOT NULL,
  endpoint_zone_connector_id bigint,
  endpoint_terminus_id bigint,
  endpoint_junction_id bigint,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT routing_path_version_record_uq UNIQUE (event_map_version_id, routing_path_id),
  CONSTRAINT routing_path_name_not_blank CHECK (length(btrim(name, E' \t\r\n')) > 0),
  CONSTRAINT routing_path_colour_hex_ck CHECK (display_colour ~ '^#[0-9A-Fa-f]{6}$'),
  CONSTRAINT routing_path_endpoint_kind_ck CHECK (endpoint_kind IN ('ZONE_CONNECTOR','TERMINUS','JUNCTION')),
  CONSTRAINT routing_path_exactly_one_endpoint_ck CHECK (
    ((endpoint_zone_connector_id IS NOT NULL)::int +
     (endpoint_terminus_id IS NOT NULL)::int +
     (endpoint_junction_id IS NOT NULL)::int) = 1),
  CONSTRAINT routing_path_endpoint_kind_target_ck CHECK (
    (endpoint_kind='ZONE_CONNECTOR' AND endpoint_zone_connector_id IS NOT NULL AND endpoint_terminus_id IS NULL AND endpoint_junction_id IS NULL) OR
    (endpoint_kind='TERMINUS' AND endpoint_zone_connector_id IS NULL AND endpoint_terminus_id IS NOT NULL AND endpoint_junction_id IS NULL) OR
    (endpoint_kind='JUNCTION' AND endpoint_zone_connector_id IS NULL AND endpoint_terminus_id IS NULL AND endpoint_junction_id IS NOT NULL)),
  CONSTRAINT routing_path_start_not_end_ck CHECK (
    endpoint_zone_connector_id IS NULL OR endpoint_zone_connector_id <> start_zone_connector_id),
  CONSTRAINT routing_path_event_map_fk FOREIGN KEY (event_map_id)
    REFERENCES design.event_map(event_map_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_event_map_version_fk FOREIGN KEY (event_map_id,event_map_version_id)
    REFERENCES design.event_map_version(event_map_id,event_map_version_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_zone_version_fk FOREIGN KEY (event_map_version_id,zone_id)
    REFERENCES design.zone(event_map_version_id,zone_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_start_connector_zone_fk FOREIGN KEY (event_map_version_id,zone_id,start_zone_connector_id)
    REFERENCES design.zone_connector(event_map_version_id,zone_id,zone_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_endpoint_connector_zone_fk FOREIGN KEY (event_map_version_id,zone_id,endpoint_zone_connector_id)
    REFERENCES design.zone_connector(event_map_version_id,zone_id,zone_connector_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_endpoint_terminus_version_fk FOREIGN KEY (event_map_version_id,endpoint_terminus_id)
    REFERENCES design.terminus(event_map_version_id,terminus_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_endpoint_junction_version_fk FOREIGN KEY (event_map_version_id,endpoint_junction_id)
    REFERENCES design.junction(event_map_version_id,junction_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT routing_path_component_identity_fk FOREIGN KEY (event_map_id,map_component_identity_id)
    REFERENCES design.map_component_identity(event_map_id,map_component_identity_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);

COMMENT ON TABLE design.routing_path IS
'Versioned named/coloured navigation offering in one Zone. One Zone Connector start and one typed endpoint. Identifies an eligible physical-path sub-network; Navigation Core calculates the route. Not a fixed ordered sequence or accessibility certification.';
COMMENT ON COLUMN design.routing_path.display_colour IS 'Hex RGB #RRGGBB used for route presentation.';

CREATE INDEX routing_path_zone_version_idx ON design.routing_path(event_map_version_id,zone_id);
CREATE UNIQUE INDEX routing_path_name_zone_version_uq
  ON design.routing_path(event_map_version_id,zone_id,lower(btrim(name, E' \t\r\n')));
COMMENT ON INDEX design.routing_path_name_zone_version_uq IS
'Routing Path names are unique within one Zone and Event Map Version, case-insensitively after trimming only leading/trailing ASCII space (U+0020), horizontal tab (U+0009), carriage return (U+000D) and line feed (U+000A). Internal whitespace is preserved; vertical tab, form feed and other Unicode whitespace are not trimmed.';
CREATE INDEX routing_path_start_connector_idx ON design.routing_path(event_map_version_id,start_zone_connector_id);
CREATE INDEX routing_path_endpoint_connector_idx ON design.routing_path(event_map_version_id,endpoint_zone_connector_id) WHERE endpoint_zone_connector_id IS NOT NULL;
CREATE INDEX routing_path_endpoint_terminus_idx ON design.routing_path(event_map_version_id,endpoint_terminus_id) WHERE endpoint_terminus_id IS NOT NULL;
CREATE INDEX routing_path_endpoint_junction_idx ON design.routing_path(event_map_version_id,endpoint_junction_id) WHERE endpoint_junction_id IS NOT NULL;

CREATE TRIGGER routing_path_version_ownership_guard
BEFORE INSERT OR UPDATE OF event_map_id,event_map_version_id,map_component_identity_id
ON design.routing_path FOR EACH ROW
EXECUTE FUNCTION design.enforce_versioned_map_component('ROUTING_PATH');

-- Lock the owning Event Map Version row in SHARE mode while authored Routing
-- Path content is written. SHARE conflicts with the NO KEY UPDATE/UPDATE row
-- lock taken by an Event Map Version lifecycle UPDATE. This serializes content
-- writes against DRAFT -> IN_REVIEW (and any other status transition).
-- This route-specific guard also preserves the generic guard's ownership and
-- stable map_component_identity_id immutability checks.
CREATE FUNCTION design.guard_routing_path_content_editable()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_event_map_id bigint;
  v_version_id bigint;
  v_status text;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.routing_path_id IS DISTINCT FROM OLD.routing_path_id THEN
      RAISE EXCEPTION 'A Routing Path primary key is immutable'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.event_map_id IS DISTINCT FROM OLD.event_map_id
       OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id THEN
      RAISE EXCEPTION 'A Routing Path cannot be reassigned to another Event Map or Event Map Version'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.map_component_identity_id IS DISTINCT FROM OLD.map_component_identity_id THEN
      RAISE EXCEPTION 'A Routing Path cannot change its stable map component identity'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  IF TG_OP = 'DELETE' THEN
    v_event_map_id := OLD.event_map_id;
    v_version_id := OLD.event_map_version_id;
  ELSE
    v_event_map_id := NEW.event_map_id;
    v_version_id := NEW.event_map_version_id;
  END IF;

  SELECT emv.status INTO v_status
  FROM design.event_map_version emv
  WHERE emv.event_map_id = v_event_map_id
    AND emv.event_map_version_id = v_version_id
  FOR SHARE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Event Map Version % is %, so Routing Path content cannot be changed',
      v_version_id, COALESCE(v_status, '<missing>')
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER routing_path_event_map_version_content_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path
FOR EACH ROW EXECUTE FUNCTION design.guard_routing_path_content_editable();

-- Many-to-many association. No sequence is stored: these are eligible edges
-- in a sub-network, not a prescribed ordered journey.
CREATE TABLE design.routing_path_path (
  event_map_version_id bigint NOT NULL,
  routing_path_id bigint NOT NULL,
  path_id bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (routing_path_id,path_id),
  FOREIGN KEY (event_map_version_id,routing_path_id)
    REFERENCES design.routing_path(event_map_version_id,routing_path_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  FOREIGN KEY (event_map_version_id,path_id)
    REFERENCES design.path(event_map_version_id,path_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX routing_path_path_physical_path_idx ON design.routing_path_path(event_map_version_id,path_id);
COMMENT ON TABLE design.routing_path_path IS
'Physical Paths eligible within a Routing Path. Many-to-many: a physical Path can be shared. Navigation Core chooses the best route through this sub-network.';

-- Association tables do not carry event_map_id, so the existing generic content
-- guard cannot be used directly. Resolve the owning Event Map Version by ID.
CREATE FUNCTION design.enforce_event_map_version_content_editable_by_version()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_version_id bigint;
  v_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_version_id := NEW.event_map_version_id;
  ELSE
    v_version_id := OLD.event_map_version_id;
    IF TG_OP = 'UPDATE' AND NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id THEN
      RAISE EXCEPTION 'An authored association cannot be reassigned to another Event Map Version'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  -- SHARE row lock conflicts with the NO KEY UPDATE/UPDATE lock acquired
  -- by Event Map Version lifecycle changes. If content wins the lock, the
  -- lifecycle transition waits for its transaction to finish. If lifecycle
  -- wins, this SELECT waits and then observes the committed non-DRAFT status
  -- under READ COMMITTED (or aborts with a serialization failure at stronger
  -- isolation), so no authored write can commit after the version transition.
  SELECT status INTO v_status
  FROM design.event_map_version
  WHERE event_map_version_id = v_version_id
  FOR SHARE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Event Map Version % is %, so authored content cannot be changed',
      v_version_id, COALESCE(v_status, '<missing>')
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER routing_path_path_event_map_version_content_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path_path
FOR EACH ROW EXECUTE FUNCTION design.enforce_event_map_version_content_editable_by_version();


-- Reusable Navder logical assets; runtime representation contract is a separate
-- dependency because current asset_representation.platform only allows BLENDER/UNITY.
CREATE TABLE design.routing_path_brand_asset (
  event_map_version_id bigint NOT NULL,
  routing_path_id bigint NOT NULL,
  asset_id bigint NOT NULL,
  asset_role text NOT NULL DEFAULT 'LOGO',
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (routing_path_id,asset_id,asset_role),
  CHECK (length(btrim(asset_role)) > 0),
  FOREIGN KEY (event_map_version_id,routing_path_id)
    REFERENCES design.routing_path(event_map_version_id,routing_path_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  FOREIGN KEY (asset_id) REFERENCES design.asset(asset_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX routing_path_brand_asset_asset_idx ON design.routing_path_brand_asset(asset_id);
COMMENT ON TABLE design.routing_path_brand_asset IS
'Reusable Navder assets (e.g. sponsor logo/icon) associated with a Routing Path for attendee presentation.';
CREATE TRIGGER routing_path_brand_asset_event_map_version_content_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path_brand_asset
FOR EACH ROW EXECUTE FUNCTION design.enforce_event_map_version_content_editable_by_version();

-- Extensible catalogue. Each changed definition receives a new version_number.
CREATE TABLE design.accessibility_criterion (
  accessibility_criterion_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  code text NOT NULL,
  version_number integer NOT NULL DEFAULT 1,
  name text NOT NULL,
  description text,
  assessment_guidance text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (code,version_number),
  CHECK (length(btrim(code)) > 0),
  CHECK (length(btrim(name)) > 0),
  CHECK (version_number > 0)
);
-- Exactly one active definition is permitted for each exact criterion code.
-- Historical versions remain in the catalogue after is_active becomes FALSE.
CREATE UNIQUE INDEX accessibility_criterion_one_active_version_uq
  ON design.accessibility_criterion (code)
  WHERE is_active;
COMMENT ON INDEX design.accessibility_criterion_one_active_version_uq IS
'Enforces at most one active version for each exact criterion code; retired versions remain as history.';
COMMENT ON TABLE design.accessibility_criterion IS
'Extensible versioned accessibility criteria catalogue; at most one active version per exact code; no fixed attendee profiles are imposed.';

-- Criterion definitions are immutable. Retire an old version by setting
-- is_active FALSE; introduce changed wording/guidance as a new version_number.
CREATE FUNCTION design.guard_accessibility_criterion_version()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Accessibility criterion versions cannot be deleted; retire them instead'
      USING ERRCODE = 'check_violation';
  END IF;

  IF NEW.accessibility_criterion_id IS DISTINCT FROM OLD.accessibility_criterion_id
     OR NEW.code IS DISTINCT FROM OLD.code
     OR NEW.version_number IS DISTINCT FROM OLD.version_number
     OR NEW.name IS DISTINCT FROM OLD.name
     OR NEW.description IS DISTINCT FROM OLD.description
     OR NEW.assessment_guidance IS DISTINCT FROM OLD.assessment_guidance
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Accessibility criterion definitions are immutable; insert a new version'
      USING ERRCODE = 'check_violation';
  END IF;

  IF OLD.is_active IS FALSE OR NEW.is_active IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'The only permitted criterion update is active to retired'
      USING ERRCODE = 'check_violation';
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$$;
CREATE TRIGGER accessibility_criterion_immutable_guard
BEFORE UPDATE OR DELETE ON design.accessibility_criterion
FOR EACH ROW EXECUTE FUNCTION design.guard_accessibility_criterion_version();

-- Catalogue mutations participate in the same table-lock protocol used by
-- assessment review. DML already takes ROW EXCLUSIVE; the explicit lock makes
-- the contract visible and ensures the trigger's intent is auditable.
CREATE FUNCTION design.lock_accessibility_criterion_catalogue_for_write()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  LOCK TABLE design.accessibility_criterion IN ROW EXCLUSIVE MODE;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER accessibility_criterion_catalogue_write_lock
BEFORE INSERT OR UPDATE OR DELETE ON design.accessibility_criterion
FOR EACH ROW EXECUTE FUNCTION design.lock_accessibility_criterion_catalogue_for_write();
COMMENT ON FUNCTION design.lock_accessibility_criterion_catalogue_for_write() IS
'Criterion catalogue writes take ROW EXCLUSIVE on the catalogue table. Assessment review takes SHARE on the same table, serializing catalogue changes against the review completeness snapshot.';


-- Assessment is pinned to one Routing Path in one exact Event Map Version.
-- Assessment lifecycle is deliberately independent of Event Map Version status:
-- staff may assess a route after its map version has been approved/published.
CREATE TABLE design.routing_path_accessibility_assessment (
  accessibility_assessment_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  event_map_version_id bigint NOT NULL,
  routing_path_id bigint NOT NULL,
  supersedes_accessibility_assessment_id bigint,
  assessment_status text NOT NULL DEFAULT 'DRAFT',
  assessed_at timestamptz,
  assessed_by_subject text,
  reviewed_at timestamptz,
  reviewed_by_subject text,
  review_notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (event_map_version_id,accessibility_assessment_id),
  UNIQUE (event_map_version_id,routing_path_id,accessibility_assessment_id),
  CHECK (assessment_status IN ('DRAFT','COMPLETED','REVIEWED','SUPERSEDED')),
  CHECK (
    (assessment_status='DRAFT' AND assessed_at IS NULL AND assessed_by_subject IS NULL
      AND reviewed_at IS NULL AND reviewed_by_subject IS NULL AND review_notes IS NULL)
    OR
    (assessment_status='COMPLETED' AND assessed_at IS NOT NULL
      AND assessed_by_subject IS NOT NULL AND length(btrim(assessed_by_subject)) > 0
      AND reviewed_at IS NULL AND reviewed_by_subject IS NULL AND review_notes IS NULL)
    OR
    (assessment_status IN ('REVIEWED','SUPERSEDED') AND assessed_at IS NOT NULL
      AND assessed_by_subject IS NOT NULL AND length(btrim(assessed_by_subject)) > 0
      AND reviewed_at IS NOT NULL AND reviewed_by_subject IS NOT NULL
      AND length(btrim(reviewed_by_subject)) > 0)
  ),
  FOREIGN KEY (event_map_version_id,routing_path_id)
    REFERENCES design.routing_path(event_map_version_id,routing_path_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  FOREIGN KEY (event_map_version_id,routing_path_id,supersedes_accessibility_assessment_id)
    REFERENCES design.routing_path_accessibility_assessment(event_map_version_id,routing_path_id,accessibility_assessment_id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CHECK (supersedes_accessibility_assessment_id IS NULL
    OR supersedes_accessibility_assessment_id <> accessibility_assessment_id)
);
CREATE UNIQUE INDEX routing_path_accessibility_assessment_single_successor_uq
  ON design.routing_path_accessibility_assessment(supersedes_accessibility_assessment_id)
  WHERE supersedes_accessibility_assessment_id IS NOT NULL;
CREATE INDEX routing_path_accessibility_assessment_route_idx
  ON design.routing_path_accessibility_assessment(event_map_version_id,routing_path_id,created_at DESC);
COMMENT ON TABLE design.routing_path_accessibility_assessment IS
'Assessment run tied to one Routing Path and exact Event Map Version. Its lifecycle is independent of Event Map Version status; staff may assess approved/published map versions. Not an accessibility certification.';
COMMENT ON COLUMN design.routing_path_accessibility_assessment.assessed_by_subject IS
'Stable actor subject from separate Studio control-plane identity system; deliberately not a cross-database FK.';
COMMENT ON COLUMN design.routing_path_accessibility_assessment.supersedes_accessibility_assessment_id IS
'Optional explicit predecessor. Must identify a previously REVIEWED assessment for the same Routing Path and Event Map Version. When this replacement becomes REVIEWED, the predecessor is automatically marked SUPERSEDED in the same transaction.';

CREATE FUNCTION design.guard_routing_path_accessibility_assessment()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_active_count bigint;
  v_result_count bigint;
  v_pending_evidence_count bigint;
  v_predecessor_status text;
  v_existing_reviewed_count bigint;
  v_existing_reviewed_id bigint;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.assessment_status <> 'DRAFT' THEN
      RAISE EXCEPTION 'Only a DRAFT accessibility assessment may be deleted'
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN OLD;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.assessment_status <> 'DRAFT' OR NEW.assessed_at IS NOT NULL
       OR NEW.assessed_by_subject IS NOT NULL OR NEW.reviewed_at IS NOT NULL
       OR NEW.reviewed_by_subject IS NOT NULL OR NEW.review_notes IS NOT NULL THEN
      RAISE EXCEPTION 'A new accessibility assessment must start as a clean DRAFT'
        USING ERRCODE = 'check_violation';
    END IF;
    -- INSERT has no existing assessment tuple to lock first. Acquire the
    -- owning Routing Path row before any predecessor assessment row. This is
    -- the common serialization point used by the controlled lifecycle functions.
    PERFORM 1
    FROM design.routing_path rp
    WHERE rp.event_map_version_id = NEW.event_map_version_id
      AND rp.routing_path_id = NEW.routing_path_id
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'The assessed Routing Path does not exist in the referenced Event Map Version'
        USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF NEW.supersedes_accessibility_assessment_id IS NOT NULL THEN
      SELECT assessment_status INTO v_predecessor_status
      FROM design.routing_path_accessibility_assessment
      WHERE event_map_version_id = NEW.event_map_version_id
        AND routing_path_id = NEW.routing_path_id
        AND accessibility_assessment_id = NEW.supersedes_accessibility_assessment_id
      FOR UPDATE;
      IF v_predecessor_status IS DISTINCT FROM 'REVIEWED' THEN
        RAISE EXCEPTION 'A replacement assessment must identify a REVIEWED predecessor for the same Routing Path and Event Map Version'
          USING ERRCODE = 'check_violation';
      END IF;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.accessibility_assessment_id IS DISTINCT FROM OLD.accessibility_assessment_id
     OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id
     OR NEW.routing_path_id IS DISTINCT FROM OLD.routing_path_id
     OR NEW.supersedes_accessibility_assessment_id IS DISTINCT FROM OLD.supersedes_accessibility_assessment_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Assessment primary key, ownership, predecessor and creation identity are immutable'
      USING ERRCODE = 'check_violation';
  END IF;

  IF NEW.assessment_status = OLD.assessment_status THEN
    IF OLD.assessment_status <> 'DRAFT' THEN
      RAISE EXCEPTION 'A non-DRAFT assessment cannot be edited without a lifecycle transition'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.assessed_at IS NOT NULL OR NEW.assessed_by_subject IS NOT NULL
       OR NEW.reviewed_at IS NOT NULL OR NEW.reviewed_by_subject IS NOT NULL
       OR NEW.review_notes IS NOT NULL THEN
      RAISE EXCEPTION 'DRAFT assessments cannot contain completion or review metadata'
        USING ERRCODE = 'check_violation';
    END IF;
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  IF OLD.assessment_status = 'DRAFT' AND NEW.assessment_status = 'COMPLETED' THEN
    IF NEW.assessed_at IS NULL OR NEW.assessed_by_subject IS NULL
       OR length(btrim(NEW.assessed_by_subject)) = 0
       OR NEW.reviewed_at IS NOT NULL OR NEW.reviewed_by_subject IS NOT NULL
       OR NEW.review_notes IS NOT NULL THEN
      RAISE EXCEPTION 'Completing an assessment requires assessor metadata and no review metadata'
        USING ERRCODE = 'check_violation';
    END IF;
  ELSIF OLD.assessment_status = 'COMPLETED' AND NEW.assessment_status = 'REVIEWED' THEN
    IF NEW.assessed_at IS DISTINCT FROM OLD.assessed_at
       OR NEW.assessed_by_subject IS DISTINCT FROM OLD.assessed_by_subject THEN
      RAISE EXCEPTION 'Assessment authorship cannot be changed during review'
        USING ERRCODE = 'check_violation';
    END IF;

    -- Serialize catalogue INSERT/UPDATE/DELETE against this completeness
    -- check. Criterion writes take ROW EXCLUSIVE; review takes SHARE. The lock
    -- is held until transaction end, so the active catalogue cannot change
    -- between the count and commit. Use READ COMMITTED for this workflow so
    -- the SELECT statements after lock acquisition see any writer that
    -- completed while the lock was being acquired.
    LOCK TABLE design.accessibility_criterion IN SHARE MODE;

    SELECT count(*) INTO v_active_count
    FROM design.accessibility_criterion c WHERE c.is_active;

    IF v_active_count = 0 THEN
      RAISE EXCEPTION 'Assessment cannot be reviewed because the accessibility criterion catalogue has zero active criteria'
        USING ERRCODE = 'check_violation';
    END IF;

    SELECT count(*) INTO v_result_count
    FROM design.routing_path_accessibility_result r
    JOIN design.accessibility_criterion c
      ON c.accessibility_criterion_id = r.accessibility_criterion_id
    WHERE r.event_map_version_id = OLD.event_map_version_id
      AND r.accessibility_assessment_id = OLD.accessibility_assessment_id
      AND c.is_active;

    IF v_result_count <> v_active_count THEN
      RAISE EXCEPTION 'Assessment cannot be reviewed: results exist for % of % active criteria',
        v_result_count, v_active_count
        USING ERRCODE = 'check_violation';
    END IF;

    -- A reviewed assessment must not strand evidence in PENDING. Both
    -- VERIFIED and REJECTED are terminal and satisfy this lifecycle gate.
    SELECT count(*) INTO v_pending_evidence_count
    FROM design.routing_path_accessibility_evidence e
    JOIN design.routing_path_accessibility_result r
      ON r.event_map_version_id = e.event_map_version_id
     AND r.accessibility_result_id = e.accessibility_result_id
    WHERE r.event_map_version_id = OLD.event_map_version_id
      AND r.accessibility_assessment_id = OLD.accessibility_assessment_id
      AND e.verification_status = 'PENDING';

    IF v_pending_evidence_count > 0 THEN
      RAISE EXCEPTION 'Assessment cannot be reviewed while % evidence item(s) remain PENDING; verify or reject each item first',
        v_pending_evidence_count
        USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.reviewed_at IS NULL OR NEW.reviewed_by_subject IS NULL
       OR length(btrim(NEW.reviewed_by_subject)) = 0 THEN
      RAISE EXCEPTION 'Reviewing an assessment requires reviewed_at and reviewed_by_subject'
        USING ERRCODE = 'check_violation';
    END IF;

    -- The controlled review function has already locked the owning Routing
    -- Path row before it UPDATEs this assessment. Reacquiring the same row lock
    -- here is re-entrant and asserts that the route still exists. Direct
    -- application UPDATEs are denied; see the privilege contract below.
    PERFORM 1
    FROM design.routing_path rp
    WHERE rp.event_map_version_id = OLD.event_map_version_id
      AND rp.routing_path_id = OLD.routing_path_id
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'The assessed Routing Path no longer exists in the referenced Event Map Version'
        USING ERRCODE = 'foreign_key_violation';
    END IF;

    PERFORM 1
    FROM design.routing_path_accessibility_assessment existing
    WHERE existing.event_map_version_id = OLD.event_map_version_id
      AND existing.routing_path_id = OLD.routing_path_id
      AND existing.accessibility_assessment_id <> OLD.accessibility_assessment_id
      AND existing.assessment_status = 'REVIEWED'
    FOR UPDATE;
    SELECT count(*), min(existing.accessibility_assessment_id)
      INTO v_existing_reviewed_count, v_existing_reviewed_id
    FROM design.routing_path_accessibility_assessment existing
    WHERE existing.event_map_version_id = OLD.event_map_version_id
      AND existing.routing_path_id = OLD.routing_path_id
      AND existing.accessibility_assessment_id <> OLD.accessibility_assessment_id
      AND existing.assessment_status = 'REVIEWED';

    IF v_existing_reviewed_count = 0
       AND NEW.supersedes_accessibility_assessment_id IS NOT NULL THEN
      RAISE EXCEPTION 'The first reviewed assessment for a Routing Path cannot supersede another assessment'
        USING ERRCODE = 'check_violation';
    ELSIF v_existing_reviewed_count = 1
       AND NEW.supersedes_accessibility_assessment_id IS DISTINCT FROM v_existing_reviewed_id THEN
      RAISE EXCEPTION 'A replacement must explicitly supersede the current reviewed assessment %', v_existing_reviewed_id
        USING ERRCODE = 'check_violation';
    ELSIF v_existing_reviewed_count > 1 THEN
      RAISE EXCEPTION 'Multiple current REVIEWED assessments already exist for Routing Path % in Event Map Version %; resolve history before reviewing another',
        OLD.routing_path_id, OLD.event_map_version_id
        USING ERRCODE = 'check_violation';
    END IF;
  ELSIF OLD.assessment_status = 'REVIEWED' AND NEW.assessment_status = 'SUPERSEDED' THEN
    IF NOT EXISTS (
      SELECT 1
      FROM design.routing_path_accessibility_assessment replacement
      WHERE replacement.event_map_version_id = OLD.event_map_version_id
        AND replacement.routing_path_id = OLD.routing_path_id
        AND replacement.supersedes_accessibility_assessment_id = OLD.accessibility_assessment_id
        AND replacement.assessment_status = 'REVIEWED'
    ) THEN
      RAISE EXCEPTION 'A reviewed assessment can only be superseded by its explicitly linked reviewed replacement'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.assessed_at IS DISTINCT FROM OLD.assessed_at
       OR NEW.assessed_by_subject IS DISTINCT FROM OLD.assessed_by_subject
       OR NEW.reviewed_at IS DISTINCT FROM OLD.reviewed_at
       OR NEW.reviewed_by_subject IS DISTINCT FROM OLD.reviewed_by_subject
       OR NEW.review_notes IS DISTINCT FROM OLD.review_notes THEN
      RAISE EXCEPTION 'Superseding an assessment cannot alter its reviewed contents'
        USING ERRCODE = 'check_violation';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid accessibility assessment transition: % to %',
      OLD.assessment_status, NEW.assessment_status
      USING ERRCODE = 'check_violation';
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$$;
CREATE TRIGGER routing_path_accessibility_assessment_lifecycle_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path_accessibility_assessment
FOR EACH ROW EXECUTE FUNCTION design.guard_routing_path_accessibility_assessment();

-- When a replacement assessment is successfully reviewed, supersede its
-- predecessor atomically in the same transaction.
CREATE FUNCTION design.supersede_replaced_accessibility_assessment()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.assessment_status IS DISTINCT FROM 'REVIEWED'
     AND NEW.assessment_status = 'REVIEWED'
     AND NEW.supersedes_accessibility_assessment_id IS NOT NULL THEN
    UPDATE design.routing_path_accessibility_assessment
       SET assessment_status = 'SUPERSEDED', updated_at = now()
     WHERE event_map_version_id = NEW.event_map_version_id
       AND routing_path_id = NEW.routing_path_id
       AND accessibility_assessment_id = NEW.supersedes_accessibility_assessment_id
       AND assessment_status = 'REVIEWED';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'The linked predecessor was not REVIEWED and could not be superseded'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER routing_path_accessibility_assessment_supersede_after_review
AFTER UPDATE OF assessment_status ON design.routing_path_accessibility_assessment
FOR EACH ROW EXECUTE FUNCTION design.supersede_replaced_accessibility_assessment();


-- Controlled lifecycle entry points. The Routing Path row is locked before
-- any assessment tuple is locked. This ordering is essential: a row-level
-- BEFORE UPDATE trigger cannot acquire the parent lock before PostgreSQL has
-- already locked the target assessment tuple for UPDATE.
--
-- These SECURITY DEFINER functions must be owned by a dedicated least-
-- privilege, NOLOGIN executor role. The DBA must revoke direct INSERT/UPDATE/
-- DELETE on the assessment table from all application roles and grant EXECUTE
-- on these functions only to the trusted Studio API database role. Do not
-- grant function execution to PUBLIC. The exact role/grant mapping is a DBA
-- deployment decision and is intentionally not guessed in this draft.
CREATE FUNCTION design.create_routing_path_accessibility_assessment(
  p_event_map_version_id bigint,
  p_routing_path_id bigint,
  p_supersedes_accessibility_assessment_id bigint DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_predecessor_status text;
  v_assessment_id bigint;
BEGIN
  PERFORM 1
  FROM design.routing_path rp
  WHERE rp.event_map_version_id = p_event_map_version_id
    AND rp.routing_path_id = p_routing_path_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Routing Path % does not exist in Event Map Version %',
      p_routing_path_id, p_event_map_version_id
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF p_supersedes_accessibility_assessment_id IS NOT NULL THEN
    SELECT a.assessment_status INTO v_predecessor_status
    FROM design.routing_path_accessibility_assessment a
    WHERE a.event_map_version_id = p_event_map_version_id
      AND a.routing_path_id = p_routing_path_id
      AND a.accessibility_assessment_id = p_supersedes_accessibility_assessment_id
    FOR UPDATE;
    IF v_predecessor_status IS DISTINCT FROM 'REVIEWED' THEN
      RAISE EXCEPTION 'Replacement predecessor must still be REVIEWED for this Routing Path and Event Map Version'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  INSERT INTO design.routing_path_accessibility_assessment (
    event_map_version_id, routing_path_id,
    supersedes_accessibility_assessment_id, assessment_status
  ) VALUES (
    p_event_map_version_id, p_routing_path_id,
    p_supersedes_accessibility_assessment_id, 'DRAFT'
  ) RETURNING accessibility_assessment_id INTO v_assessment_id;

  RETURN v_assessment_id;
END;
$function$;
REVOKE ALL ON FUNCTION design.create_routing_path_accessibility_assessment(bigint,bigint,bigint) FROM PUBLIC;
COMMENT ON FUNCTION design.create_routing_path_accessibility_assessment(bigint,bigint,bigint) IS
'Controlled assessment creation. Locks Routing Path first, then optional reviewed predecessor, then inserts the DRAFT. SECURITY DEFINER owner and EXECUTE grants must be assigned by DBA to a dedicated least-privilege executor and trusted Studio API role.';

CREATE FUNCTION design.complete_routing_path_accessibility_assessment(
  p_event_map_version_id bigint,
  p_routing_path_id bigint,
  p_accessibility_assessment_id bigint,
  p_assessed_by_subject text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_status text;
BEGIN
  PERFORM 1
  FROM design.routing_path rp
  WHERE rp.event_map_version_id = p_event_map_version_id
    AND rp.routing_path_id = p_routing_path_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Routing Path % does not exist in Event Map Version %',
      p_routing_path_id, p_event_map_version_id
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  SELECT a.assessment_status INTO v_status
  FROM design.routing_path_accessibility_assessment a
  WHERE a.event_map_version_id = p_event_map_version_id
    AND a.routing_path_id = p_routing_path_id
    AND a.accessibility_assessment_id = p_accessibility_assessment_id
  FOR UPDATE;
  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Only a DRAFT assessment can be completed'
      USING ERRCODE = 'check_violation';
  END IF;
  IF p_assessed_by_subject IS NULL OR length(btrim(p_assessed_by_subject)) = 0 THEN
    RAISE EXCEPTION 'Completing an assessment requires a nonblank assessor subject'
      USING ERRCODE = 'check_violation';
  END IF;

  UPDATE design.routing_path_accessibility_assessment
     SET assessment_status = 'COMPLETED',
         assessed_at = clock_timestamp(),
         assessed_by_subject = p_assessed_by_subject
   WHERE event_map_version_id = p_event_map_version_id
     AND routing_path_id = p_routing_path_id
     AND accessibility_assessment_id = p_accessibility_assessment_id;
END;
$function$;
REVOKE ALL ON FUNCTION design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text) FROM PUBLIC;
COMMENT ON FUNCTION design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text) IS
'Controlled DRAFT-to-COMPLETED transition. Locks Routing Path before assessment. SECURITY DEFINER owner and EXECUTE grants are a DBA deployment decision.';

CREATE FUNCTION design.review_routing_path_accessibility_assessment(
  p_event_map_version_id bigint,
  p_routing_path_id bigint,
  p_accessibility_assessment_id bigint,
  p_reviewed_by_subject text,
  p_review_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_status text;
BEGIN
  -- Critical ordering: acquire the shared per-Routing-Path serialization
  -- point before the assessment tuple lock acquired by SELECT FOR UPDATE and
  -- the UPDATE below. The row trigger then performs completeness checks and
  -- locks the catalogue/current predecessor while this route lock is held.
  PERFORM 1
  FROM design.routing_path rp
  WHERE rp.event_map_version_id = p_event_map_version_id
    AND rp.routing_path_id = p_routing_path_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Routing Path % does not exist in Event Map Version %',
      p_routing_path_id, p_event_map_version_id
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  SELECT a.assessment_status INTO v_status
  FROM design.routing_path_accessibility_assessment a
  WHERE a.event_map_version_id = p_event_map_version_id
    AND a.routing_path_id = p_routing_path_id
    AND a.accessibility_assessment_id = p_accessibility_assessment_id
  FOR UPDATE;
  IF v_status IS DISTINCT FROM 'COMPLETED' THEN
    RAISE EXCEPTION 'Only a COMPLETED assessment can be reviewed'
      USING ERRCODE = 'check_violation';
  END IF;
  IF p_reviewed_by_subject IS NULL OR length(btrim(p_reviewed_by_subject)) = 0 THEN
    RAISE EXCEPTION 'Reviewing an assessment requires a nonblank reviewer subject'
      USING ERRCODE = 'check_violation';
  END IF;

  UPDATE design.routing_path_accessibility_assessment
     SET assessment_status = 'REVIEWED',
         reviewed_at = clock_timestamp(),
         reviewed_by_subject = p_reviewed_by_subject,
         review_notes = p_review_notes
   WHERE event_map_version_id = p_event_map_version_id
     AND routing_path_id = p_routing_path_id
     AND accessibility_assessment_id = p_accessibility_assessment_id;
END;
$function$;
REVOKE ALL ON FUNCTION design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text) FROM PUBLIC;
COMMENT ON FUNCTION design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text) IS
'Controlled COMPLETED-to-REVIEWED transition. Locks Routing Path before assessment tuple, then trigger locks criterion catalogue and current reviewed predecessor. SECURITY DEFINER owner and EXECUTE grants are a DBA deployment decision.';

CREATE TABLE design.routing_path_accessibility_result (
  accessibility_result_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  event_map_version_id bigint NOT NULL,
  accessibility_assessment_id bigint NOT NULL,
  accessibility_criterion_id bigint NOT NULL,
  outcome text NOT NULL,
  evaluation_source text NOT NULL,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (event_map_version_id,accessibility_assessment_id,accessibility_criterion_id),
  UNIQUE (event_map_version_id,accessibility_result_id),
  CHECK (outcome IN ('MEETS','DOES_NOT_MEET','UNVERIFIED','NOT_APPLICABLE')),
  CHECK (evaluation_source IN ('NETWORK_ATTRIBUTES','SURVEY','MANUAL_REVIEW')),
  CHECK (outcome <> 'NOT_APPLICABLE' OR (notes IS NOT NULL AND length(btrim(notes)) > 0)),
  FOREIGN KEY (event_map_version_id,accessibility_assessment_id)
    REFERENCES design.routing_path_accessibility_assessment(event_map_version_id,accessibility_assessment_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
  FOREIGN KEY (accessibility_criterion_id)
    REFERENCES design.accessibility_criterion(accessibility_criterion_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX routing_path_accessibility_result_criterion_idx
  ON design.routing_path_accessibility_result(accessibility_criterion_id);
COMMENT ON TABLE design.routing_path_accessibility_result IS
'Criterion-level finding for permanent physical characteristics only. UNVERIFIED is distinct from DOES_NOT_MEET. Survey is optional. Temporary/weather-dependent surface conditions are excluded.';

-- Lock the parent assessment for every child write. This serializes result
-- changes against COMPLETED/REVIEWED transitions and their completeness check.
CREATE FUNCTION design.guard_routing_path_accessibility_result()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_status text;
  v_assessment_id bigint;
  v_version_id bigint;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_assessment_id := OLD.accessibility_assessment_id;
    v_version_id := OLD.event_map_version_id;
  ELSE
    v_assessment_id := NEW.accessibility_assessment_id;
    v_version_id := NEW.event_map_version_id;
  END IF;

  SELECT assessment_status INTO v_status
  FROM design.routing_path_accessibility_assessment
  WHERE accessibility_assessment_id = v_assessment_id
    AND event_map_version_id = v_version_id
  FOR UPDATE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Criterion results can only be changed while their assessment is DRAFT'
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'UPDATE' AND (
       NEW.accessibility_result_id IS DISTINCT FROM OLD.accessibility_result_id
       OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id
       OR NEW.accessibility_assessment_id IS DISTINCT FROM OLD.accessibility_assessment_id
       OR NEW.accessibility_criterion_id IS DISTINCT FROM OLD.accessibility_criterion_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
     ) THEN
    RAISE EXCEPTION 'Result identity and criterion assignment are immutable'
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER routing_path_accessibility_result_lifecycle_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path_accessibility_result
FOR EACH ROW EXECUTE FUNCTION design.guard_routing_path_accessibility_result();

CREATE TABLE design.routing_path_accessibility_evidence (
  accessibility_evidence_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  event_map_version_id bigint NOT NULL,
  accessibility_result_id bigint NOT NULL,
  evidence_uri text NOT NULL,
  media_type text,
  sha256 text,
  description text,
  captured_at timestamptz,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  recorded_by_subject text NOT NULL,
  verification_status text NOT NULL DEFAULT 'PENDING',
  verified_at timestamptz,
  verified_by_subject text,
  verification_notes text,
  CHECK (length(btrim(evidence_uri)) > 0),
  CHECK (length(btrim(recorded_by_subject)) > 0),
  CHECK (sha256 IS NULL OR sha256 ~ '^[0-9A-Fa-f]{64}$'),
  CHECK (verification_status IN ('PENDING','VERIFIED','REJECTED')),
  CHECK (
    (verification_status='PENDING' AND verified_at IS NULL AND verified_by_subject IS NULL AND verification_notes IS NULL) OR
    (verification_status IN ('VERIFIED','REJECTED') AND verified_at IS NOT NULL AND verified_by_subject IS NOT NULL AND length(btrim(verified_by_subject)) > 0)
  ),
  FOREIGN KEY (event_map_version_id,accessibility_result_id)
    REFERENCES design.routing_path_accessibility_result(event_map_version_id,accessibility_result_id) ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX routing_path_accessibility_evidence_result_idx
  ON design.routing_path_accessibility_evidence(event_map_version_id,accessibility_result_id);
COMMENT ON TABLE design.routing_path_accessibility_evidence IS
'Survey/supporting evidence for permanent characteristics and its separate verification state. Survey is optional. Evidence bytes stay in approved object storage; this table stores the immutable reference and optional SHA-256.';

-- Evidence operations lock the owning assessment (through the result) so that
-- verification cannot race with assessment review.
CREATE FUNCTION design.guard_routing_path_accessibility_evidence()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_status text;
  v_assessment_id bigint;
BEGIN
  SELECT a.assessment_status, a.accessibility_assessment_id
    INTO v_status, v_assessment_id
  FROM design.routing_path_accessibility_result r
  JOIN design.routing_path_accessibility_assessment a
    ON a.event_map_version_id = r.event_map_version_id
   AND a.accessibility_assessment_id = r.accessibility_assessment_id
  WHERE r.event_map_version_id = CASE WHEN TG_OP='DELETE' THEN OLD.event_map_version_id ELSE NEW.event_map_version_id END
    AND r.accessibility_result_id = CASE WHEN TG_OP='DELETE' THEN OLD.accessibility_result_id ELSE NEW.accessibility_result_id END
  FOR UPDATE OF a;

  IF v_assessment_id IS NULL THEN
    RAISE EXCEPTION 'Evidence must reference a result belonging to an existing assessment'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF v_status IS DISTINCT FROM 'DRAFT' OR NEW.verification_status <> 'PENDING'
       OR NEW.verified_at IS NOT NULL OR NEW.verified_by_subject IS NOT NULL
       OR NEW.verification_notes IS NOT NULL THEN
      RAISE EXCEPTION 'Evidence must be added as PENDING while its assessment is DRAFT'
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    IF v_status IS DISTINCT FROM 'DRAFT' THEN
      RAISE EXCEPTION 'Evidence can only be deleted while its assessment is DRAFT'
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN OLD;
  END IF;

  IF NEW.accessibility_evidence_id IS DISTINCT FROM OLD.accessibility_evidence_id
     OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id
     OR NEW.accessibility_result_id IS DISTINCT FROM OLD.accessibility_result_id
     OR NEW.evidence_uri IS DISTINCT FROM OLD.evidence_uri
     OR NEW.media_type IS DISTINCT FROM OLD.media_type
     OR NEW.sha256 IS DISTINCT FROM OLD.sha256
     OR NEW.description IS DISTINCT FROM OLD.description
     OR NEW.captured_at IS DISTINCT FROM OLD.captured_at
     OR NEW.recorded_at IS DISTINCT FROM OLD.recorded_at
     OR NEW.recorded_by_subject IS DISTINCT FROM OLD.recorded_by_subject THEN
    RAISE EXCEPTION 'Evidence reference and capture metadata are immutable after insertion'
      USING ERRCODE = 'check_violation';
  END IF;

  IF v_status NOT IN ('DRAFT','COMPLETED')
     OR OLD.verification_status <> 'PENDING'
     OR NEW.verification_status NOT IN ('VERIFIED','REJECTED')
     OR NEW.verified_at IS NULL OR NEW.verified_by_subject IS NULL
     OR length(btrim(NEW.verified_by_subject)) = 0 THEN
    RAISE EXCEPTION 'Evidence verification must be a one-way PENDING to VERIFIED/REJECTED transition before review'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;
CREATE TRIGGER routing_path_accessibility_evidence_lifecycle_guard
BEFORE INSERT OR UPDATE OR DELETE ON design.routing_path_accessibility_evidence
FOR EACH ROW EXECUTE FUNCTION design.guard_routing_path_accessibility_evidence();

/* ===== v0.10 SECURITY HARDENING AND ROLE GRANTS ===== */
-- Trigger functions below execute with the executor's restricted privileges.
-- All object references remain schema-qualified and search_path excludes
-- application-writable schemas.

CREATE OR REPLACE FUNCTION design.guard_routing_path_content_editable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_event_map_id bigint;
  v_version_id bigint;
  v_status text;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.routing_path_id IS DISTINCT FROM OLD.routing_path_id THEN
      RAISE EXCEPTION 'A Routing Path primary key is immutable'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.event_map_id IS DISTINCT FROM OLD.event_map_id
       OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id THEN
      RAISE EXCEPTION 'A Routing Path cannot be reassigned to another Event Map or Event Map Version'
        USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.map_component_identity_id IS DISTINCT FROM OLD.map_component_identity_id THEN
      RAISE EXCEPTION 'A Routing Path cannot change its stable map component identity'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  IF TG_OP = 'DELETE' THEN
    v_event_map_id := OLD.event_map_id;
    v_version_id := OLD.event_map_version_id;
  ELSE
    v_event_map_id := NEW.event_map_id;
    v_version_id := NEW.event_map_version_id;
  END IF;

  SELECT emv.status INTO v_status
  FROM design.event_map_version emv
  WHERE emv.event_map_id = v_event_map_id
    AND emv.event_map_version_id = v_version_id
  FOR SHARE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Event Map Version % is %, so Routing Path content cannot be changed',
      v_version_id, COALESCE(v_status, '<missing>')
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION design.enforce_event_map_version_content_editable_by_version()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_version_id bigint;
  v_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_version_id := NEW.event_map_version_id;
  ELSE
    v_version_id := OLD.event_map_version_id;
    IF TG_OP = 'UPDATE' AND NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id THEN
      RAISE EXCEPTION 'An authored association cannot be reassigned to another Event Map Version'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  SELECT status INTO v_status
  FROM design.event_map_version
  WHERE event_map_version_id = v_version_id
  FOR SHARE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Event Map Version % is %, so authored content cannot be changed',
      v_version_id, COALESCE(v_status, '<missing>')
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION design.guard_routing_path_accessibility_result()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_status text;
  v_assessment_id bigint;
  v_version_id bigint;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_assessment_id := OLD.accessibility_assessment_id;
    v_version_id := OLD.event_map_version_id;
  ELSE
    v_assessment_id := NEW.accessibility_assessment_id;
    v_version_id := NEW.event_map_version_id;
  END IF;

  SELECT assessment_status INTO v_status
  FROM design.routing_path_accessibility_assessment
  WHERE accessibility_assessment_id = v_assessment_id
    AND event_map_version_id = v_version_id
  FOR UPDATE;

  IF v_status IS DISTINCT FROM 'DRAFT' THEN
    RAISE EXCEPTION 'Criterion results can only be changed while their assessment is DRAFT'
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'UPDATE' AND (
       NEW.accessibility_result_id IS DISTINCT FROM OLD.accessibility_result_id
       OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id
       OR NEW.accessibility_assessment_id IS DISTINCT FROM OLD.accessibility_assessment_id
       OR NEW.accessibility_criterion_id IS DISTINCT FROM OLD.accessibility_criterion_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
     ) THEN
    RAISE EXCEPTION 'Result identity and criterion assignment are immutable'
      USING ERRCODE = 'check_violation';
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION design.guard_routing_path_accessibility_evidence()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_status text;
  v_assessment_id bigint;
BEGIN
  SELECT a.assessment_status, a.accessibility_assessment_id
    INTO v_status, v_assessment_id
  FROM design.routing_path_accessibility_result r
  JOIN design.routing_path_accessibility_assessment a
    ON a.event_map_version_id = r.event_map_version_id
   AND a.accessibility_assessment_id = r.accessibility_assessment_id
  WHERE r.event_map_version_id = CASE WHEN TG_OP='DELETE' THEN OLD.event_map_version_id ELSE NEW.event_map_version_id END
    AND r.accessibility_result_id = CASE WHEN TG_OP='DELETE' THEN OLD.accessibility_result_id ELSE NEW.accessibility_result_id END
  FOR UPDATE OF a;

  IF v_assessment_id IS NULL THEN
    RAISE EXCEPTION 'Evidence must reference a result belonging to an existing assessment'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF v_status IS DISTINCT FROM 'DRAFT' OR NEW.verification_status <> 'PENDING'
       OR NEW.verified_at IS NOT NULL OR NEW.verified_by_subject IS NOT NULL
       OR NEW.verification_notes IS NOT NULL THEN
      RAISE EXCEPTION 'Evidence must be added as PENDING while its assessment is DRAFT'
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    IF v_status IS DISTINCT FROM 'DRAFT' THEN
      RAISE EXCEPTION 'Evidence can only be deleted while its assessment is DRAFT'
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN OLD;
  END IF;

  IF NEW.accessibility_evidence_id IS DISTINCT FROM OLD.accessibility_evidence_id
     OR NEW.event_map_version_id IS DISTINCT FROM OLD.event_map_version_id
     OR NEW.accessibility_result_id IS DISTINCT FROM OLD.accessibility_result_id
     OR NEW.evidence_uri IS DISTINCT FROM OLD.evidence_uri
     OR NEW.media_type IS DISTINCT FROM OLD.media_type
     OR NEW.sha256 IS DISTINCT FROM OLD.sha256
     OR NEW.description IS DISTINCT FROM OLD.description
     OR NEW.captured_at IS DISTINCT FROM OLD.captured_at
     OR NEW.recorded_at IS DISTINCT FROM OLD.recorded_at
     OR NEW.recorded_by_subject IS DISTINCT FROM OLD.recorded_by_subject THEN
    RAISE EXCEPTION 'Evidence reference and capture metadata are immutable after insertion'
      USING ERRCODE = 'check_violation';
  END IF;

  IF v_status NOT IN ('DRAFT','COMPLETED')
     OR OLD.verification_status <> 'PENDING'
     OR NEW.verification_status NOT IN ('VERIFIED','REJECTED')
     OR NEW.verified_at IS NULL OR NEW.verified_by_subject IS NULL
     OR length(btrim(NEW.verified_by_subject)) = 0 THEN
    RAISE EXCEPTION 'Evidence verification must be a one-way PENDING to VERIFIED/REJECTED transition before review'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$function$;

-- Grant only the privileges required by the SECURITY DEFINER code.
-- FOR UPDATE / FOR SHARE requires UPDATE privilege on at least one column of
-- the locked relation. Column-level UPDATE is used on updated_at for the two
-- parent tables; the lifecycle executor cannot update Event Map Version status.

GRANT USAGE ON SCHEMA design TO navder_studio_approval_executor;
GRANT USAGE ON SCHEMA design TO navder_studio_design_rw;

GRANT SELECT ON TABLE
  design.event_map_version,
  design.routing_path,
  design.accessibility_criterion,
  design.routing_path_accessibility_assessment,
  design.routing_path_accessibility_result,
  design.routing_path_accessibility_evidence
TO navder_studio_approval_executor;

-- Remove the pre-existing direct column-level status grant found in the
-- production baseline. The executor must never change Event Map Version status.
REVOKE UPDATE (status)
ON TABLE design.event_map_version
FROM navder_studio_approval_executor;

GRANT UPDATE (updated_at)
ON TABLE design.event_map_version
TO navder_studio_approval_executor;

GRANT UPDATE (updated_at)
ON TABLE design.routing_path
TO navder_studio_approval_executor;

GRANT INSERT (
  event_map_version_id,
  routing_path_id,
  supersedes_accessibility_assessment_id,
  assessment_status
)
ON TABLE design.routing_path_accessibility_assessment
TO navder_studio_approval_executor;

GRANT UPDATE (
  assessment_status,
  assessed_at,
  assessed_by_subject,
  reviewed_at,
  reviewed_by_subject,
  review_notes,
  updated_at
)
ON TABLE design.routing_path_accessibility_assessment
TO navder_studio_approval_executor;

-- The executor must own the SECURITY DEFINER functions. CREATE is granted
-- temporarily because PostgreSQL requires the new owner to have CREATE on the
-- containing schema at ownership-transfer time. It is revoked immediately.
GRANT CREATE ON SCHEMA design TO navder_studio_approval_executor;

ALTER FUNCTION design.guard_routing_path_content_editable()
  OWNER TO navder_studio_approval_executor;
ALTER FUNCTION design.enforce_event_map_version_content_editable_by_version()
  OWNER TO navder_studio_approval_executor;
ALTER FUNCTION design.guard_routing_path_accessibility_result()
  OWNER TO navder_studio_approval_executor;
ALTER FUNCTION design.guard_routing_path_accessibility_evidence()
  OWNER TO navder_studio_approval_executor;

ALTER FUNCTION design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)
  OWNER TO navder_studio_approval_executor;
ALTER FUNCTION design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)
  OWNER TO navder_studio_approval_executor;
ALTER FUNCTION design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)
  OWNER TO navder_studio_approval_executor;

REVOKE CREATE ON SCHEMA design FROM navder_studio_approval_executor;

-- Trigger functions are invoked through their attached triggers, not directly
-- by application code. Remove default PUBLIC EXECUTE.
REVOKE ALL ON FUNCTION design.guard_routing_path_content_editable() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.enforce_event_map_version_content_editable_by_version() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_routing_path_accessibility_result() FROM PUBLIC;
REVOKE ALL ON FUNCTION design.guard_routing_path_accessibility_evidence() FROM PUBLIC;

-- Remove any direct assessment lifecycle route around the controlled wrappers.
-- Revoke from PUBLIC and the known application/infrastructure roles; then
-- explicitly restore the intended read-only application access.
REVOKE ALL ON TABLE design.routing_path_accessibility_assessment
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control,
       navder_geospatial_admin_rw, navder_asset_pipeline_rw;

GRANT SELECT ON TABLE design.routing_path_accessibility_assessment
  TO navder_studio_design_rw;

REVOKE ALL ON TABLE design.accessibility_criterion
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control,
       navder_geospatial_admin_rw, navder_asset_pipeline_rw;
GRANT SELECT ON TABLE design.accessibility_criterion
  TO navder_studio_design_rw;

REVOKE ALL ON TABLE design.routing_path,
  design.routing_path_path,
  design.routing_path_brand_asset
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control,
       navder_geospatial_admin_rw, navder_asset_pipeline_rw;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE design.routing_path,
  design.routing_path_path,
  design.routing_path_brand_asset
TO navder_studio_design_rw;

REVOKE ALL ON TABLE design.routing_path_accessibility_result,
  design.routing_path_accessibility_evidence
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control,
       navder_geospatial_admin_rw, navder_asset_pipeline_rw;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
  design.routing_path_accessibility_result,
  design.routing_path_accessibility_evidence
TO navder_studio_design_rw;

-- The generic component-identity trigger remains SECURITY INVOKER. It reads
-- this table while a Routing Path is authored, so the Studio API gets SELECT
-- only; it does not receive identity-table write privileges.
GRANT SELECT ON TABLE design.map_component_identity
TO navder_studio_design_rw;

-- Only the Studio design API role may invoke the three controlled lifecycle
-- functions. PUBLIC and the other known application roles remain excluded.
REVOKE ALL ON FUNCTION design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control, navder_geospatial_admin_rw, navder_asset_pipeline_rw;
REVOKE ALL ON FUNCTION design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control, navder_geospatial_admin_rw, navder_asset_pipeline_rw;
REVOKE ALL ON FUNCTION design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)
  FROM PUBLIC, navder_studio_design_rw, navder_studio_control, navder_geospatial_admin_rw, navder_asset_pipeline_rw;

GRANT EXECUTE ON FUNCTION design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)
  TO navder_studio_design_rw;
GRANT EXECUTE ON FUNCTION design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)
  TO navder_studio_design_rw;
GRANT EXECUTE ON FUNCTION design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)
  TO navder_studio_design_rw;

COMMENT ON FUNCTION design.guard_routing_path_content_editable() IS
'SECURITY DEFINER trigger guard owned by navder_studio_approval_executor. Locks the owning Event Map Version and enforces DRAFT-only Routing Path authoring.';
COMMENT ON FUNCTION design.enforce_event_map_version_content_editable_by_version() IS
'SECURITY DEFINER trigger guard owned by navder_studio_approval_executor. Locks the owning Event Map Version and enforces DRAFT-only association authoring.';
COMMENT ON FUNCTION design.guard_routing_path_accessibility_result() IS
'SECURITY DEFINER trigger guard owned by navder_studio_approval_executor. Locks the parent assessment and permits result writes only while DRAFT.';
COMMENT ON FUNCTION design.guard_routing_path_accessibility_evidence() IS
'SECURITY DEFINER trigger guard owned by navder_studio_approval_executor. Locks the parent assessment and enforces evidence lifecycle rules.';

-- End-of-patch summary. The companion verification script performs the full
-- effective-privilege and ownership assertions.
SELECT
  current_database() AS database_name,
  current_user AS patch_role,
  'v0.10 security hardening patch applied inside this transaction' AS status;


DO $production_postflight$
DECLARE
  v_table_count integer;
  v_function_count integer;
  v_trigger_count integer;
  v_bad_functions text;
BEGIN
  SELECT count(*) INTO v_table_count
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'design' AND c.relkind IN ('r','p')
    AND c.relname IN (
      'routing_path','routing_path_path','routing_path_brand_asset',
      'accessibility_criterion','routing_path_accessibility_assessment',
      'routing_path_accessibility_result','routing_path_accessibility_evidence'
    );
  IF v_table_count <> 7 THEN
    RAISE EXCEPTION 'Postflight failed: expected 7 Routing Path/Accessibility tables, found %', v_table_count;
  END IF;

  SELECT count(*) INTO v_function_count
  FROM pg_proc p
  WHERE p.oid IN (
    'design.guard_routing_path_content_editable()'::regprocedure,
    'design.enforce_event_map_version_content_editable_by_version()'::regprocedure,
    'design.guard_routing_path_accessibility_result()'::regprocedure,
    'design.guard_routing_path_accessibility_evidence()'::regprocedure,
    'design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)'::regprocedure,
    'design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)'::regprocedure,
    'design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)'::regprocedure
  ) AND p.prosecdef
    AND p.proowner = (SELECT oid FROM pg_roles WHERE rolname='navder_studio_approval_executor')
    AND p.proconfig @> ARRAY['search_path=pg_catalog, pg_temp'];
  IF v_function_count <> 7 THEN
    RAISE EXCEPTION 'Postflight failed: expected seven executor-owned SECURITY DEFINER functions with hardened search_path; found %', v_function_count;
  END IF;

  SELECT count(*) INTO v_trigger_count
  FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
  JOIN pg_namespace n ON n.oid=c.relnamespace
  JOIN pg_proc p ON p.oid=t.tgfoid
  WHERE NOT t.tgisinternal AND n.nspname='design'
    AND p.prosecdef
    AND p.proowner = (SELECT oid FROM pg_roles WHERE rolname='navder_studio_approval_executor')
    AND t.tgname IN (
      'routing_path_event_map_version_content_guard',
      'routing_path_path_event_map_version_content_guard',
      'routing_path_brand_asset_event_map_version_content_guard',
      'routing_path_accessibility_result_lifecycle_guard',
      'routing_path_accessibility_evidence_lifecycle_guard'
    );
  IF v_trigger_count <> 5 THEN
    RAISE EXCEPTION 'Postflight failed: expected five hardened content/lifecycle guards, found %', v_trigger_count;
  END IF;

  IF NOT has_table_privilege('navder_studio_design_rw','design.routing_path','SELECT')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path','INSERT')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path_path','UPDATE')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path_brand_asset','DELETE')
     OR NOT has_table_privilege('navder_studio_design_rw','design.accessibility_criterion','SELECT')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_assessment','SELECT')
     OR has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_assessment','INSERT')
     OR has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_assessment','UPDATE')
     OR has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_assessment','DELETE')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_result','INSERT')
     OR NOT has_table_privilege('navder_studio_design_rw','design.routing_path_accessibility_evidence','UPDATE')
     OR NOT has_table_privilege('navder_studio_design_rw','design.map_component_identity','SELECT') THEN
    RAISE EXCEPTION 'Postflight failed: Studio API table privilege model does not match the approved matrix';
  END IF;

  IF NOT has_function_privilege('navder_studio_design_rw','design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)','EXECUTE')
     OR NOT has_function_privilege('navder_studio_design_rw','design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)','EXECUTE')
     OR NOT has_function_privilege('navder_studio_design_rw','design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f',p.proowner))) a
       WHERE p.oid IN (
         'design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)'::regprocedure,
         'design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)'::regprocedure,
         'design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)'::regprocedure
       ) AND a.grantee=0 AND a.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Postflight failed: assessment lifecycle function EXECUTE policy is incorrect';
  END IF;

  IF has_column_privilege('navder_studio_approval_executor','design.event_map_version','status','UPDATE')
     OR NOT has_column_privilege('navder_studio_approval_executor','design.event_map_version','updated_at','UPDATE')
     OR NOT has_column_privilege('navder_studio_approval_executor','design.routing_path','updated_at','UPDATE') THEN
    RAISE EXCEPTION 'Postflight failed: executor parent-row locking privileges are incorrect';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl, acldefault('r',c.relowner))) a
    WHERE n.nspname='design'
      AND c.relname IN (
        'routing_path','routing_path_path','routing_path_brand_asset',
        'accessibility_criterion','routing_path_accessibility_assessment',
        'routing_path_accessibility_result','routing_path_accessibility_evidence'
      ) AND a.grantee=0
  ) THEN
    RAISE EXCEPTION 'Postflight failed: PUBLIC has privileges on one or more new tables';
  END IF;

  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('navder_studio_design_rw'),('navder_studio_control'),
      ('navder_geospatial_admin_rw'),('navder_asset_pipeline_rw')
    ) AS r(role_name)
    WHERE has_table_privilege(r.role_name,'design.routing_path_accessibility_assessment','INSERT')
       OR has_table_privilege(r.role_name,'design.routing_path_accessibility_assessment','UPDATE')
       OR has_table_privilege(r.role_name,'design.routing_path_accessibility_assessment','DELETE')
  ) THEN
    RAISE EXCEPTION 'Postflight failed: an application/infrastructure role has direct assessment DML';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f',p.proowner))) a
    WHERE p.oid IN (
      'design.guard_routing_path_content_editable()'::regprocedure,
      'design.enforce_event_map_version_content_editable_by_version()'::regprocedure,
      'design.guard_routing_path_accessibility_result()'::regprocedure,
      'design.guard_routing_path_accessibility_evidence()'::regprocedure,
      'design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)'::regprocedure,
      'design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)'::regprocedure,
      'design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)'::regprocedure
    ) AND a.grantee=0 AND a.privilege_type='EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Postflight failed: PUBLIC retains EXECUTE on one or more hardened functions';
  END IF;

  RAISE NOTICE 'PASS: production Routing Path + Accessibility schema and security postflight';
END;
$production_postflight$;

SELECT current_database() AS database_name,
       current_user AS migration_role,
       'SUCCESS — Routing Path + Accessibility schema and role grants are ready for commit' AS migration_status;
