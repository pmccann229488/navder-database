/*
Navder Routing Path + Accessibility — v0.10 SECURITY HARDENING PATCH
Target: the v0.9 candidate already installed in navder_migration_test.
This is an UPGRADE PATCH, NOT the full seven-table DDL migration.
Do NOT run the v0.9 DDL again. Do NOT run this against production.

Purpose:
1. Convert four row-trigger functions that perform parent/version row locks
   into SECURITY DEFINER functions owned by the dedicated NOLOGIN executor.
2. Transfer the three existing lifecycle SECURITY DEFINER functions to that
   same executor.
3. Give the executor only the privileges needed by these functions.
4. Grant the Studio design API role explicit authoring/result/evidence access,
   read-only assessment/catalogue access, and EXECUTE on lifecycle wrappers.
5. Keep direct assessment-table DML unavailable to application roles.

Run only after reviewing this file:
psql -X -v ON_ERROR_STOP=1 -1 -d navder_migration_test \
  -f navder_routing_accessibility_dba_security_patch_v0_10.sql

The entire patch is transactional. A failure rolls back all changes.
*/

DO $preflight$
DECLARE
  v_superuser boolean;
  v_executor_login boolean;
  v_executor_super boolean;
  v_executor_createrole boolean;
  v_executor_createdb boolean;
  v_executor_replication boolean;
  v_executor_bypassrls boolean;
  v_design_login boolean;
  v_design_super boolean;
BEGIN
  IF current_database() <> 'navder_migration_test' THEN
    RAISE EXCEPTION 'This v0.10 patch is restricted to navder_migration_test; current database is %',
      current_database();
  END IF;

  SELECT rolsuper INTO v_superuser
  FROM pg_roles WHERE rolname = current_user;
  IF NOT COALESCE(v_superuser, false) THEN
    RAISE EXCEPTION 'Run this reviewed ownership/privilege patch as a PostgreSQL superuser';
  END IF;

  SELECT rolcanlogin, rolsuper, rolcreaterole, rolcreatedb,
         rolreplication, rolbypassrls
    INTO v_executor_login, v_executor_super, v_executor_createrole,
         v_executor_createdb, v_executor_replication, v_executor_bypassrls
  FROM pg_roles
  WHERE rolname = 'navder_studio_approval_executor';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Required role navder_studio_approval_executor does not exist';
  END IF;

  IF v_executor_login OR v_executor_super OR v_executor_createrole
     OR v_executor_createdb OR v_executor_replication OR v_executor_bypassrls THEN
    RAISE EXCEPTION 'navder_studio_approval_executor is not a suitably restricted NOLOGIN role';
  END IF;

  SELECT rolcanlogin, rolsuper
    INTO v_design_login, v_design_super
  FROM pg_roles
  WHERE rolname = 'navder_studio_design_rw';

  IF NOT FOUND OR NOT v_design_login OR v_design_super THEN
    RAISE EXCEPTION 'navder_studio_design_rw must exist as a LOGIN, non-superuser role';
  END IF;

  IF pg_has_role('navder_studio_design_rw',
                 'navder_studio_approval_executor', 'MEMBER')
     OR pg_has_role('navder_studio_approval_executor',
                    'navder_studio_design_rw', 'MEMBER') THEN
    RAISE EXCEPTION 'Unexpected role membership exists between the Studio API role and executor';
  END IF;

  IF to_regclass('design.routing_path') IS NULL
     OR to_regclass('design.routing_path_path') IS NULL
     OR to_regclass('design.routing_path_brand_asset') IS NULL
     OR to_regclass('design.accessibility_criterion') IS NULL
     OR to_regclass('design.routing_path_accessibility_assessment') IS NULL
     OR to_regclass('design.routing_path_accessibility_result') IS NULL
     OR to_regclass('design.routing_path_accessibility_evidence') IS NULL
     OR to_regclass('design.event_map_version') IS NULL
     OR to_regclass('design.map_component_identity') IS NULL THEN
    RAISE EXCEPTION 'Expected v0.9 or baseline tables are missing; do not apply this patch';
  END IF;

  IF to_regprocedure('design.guard_routing_path_content_editable()') IS NULL
     OR to_regprocedure('design.enforce_event_map_version_content_editable_by_version()') IS NULL
     OR to_regprocedure('design.guard_routing_path_accessibility_result()') IS NULL
     OR to_regprocedure('design.guard_routing_path_accessibility_evidence()') IS NULL
     OR to_regprocedure('design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)') IS NULL
     OR to_regprocedure('design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)') IS NULL
     OR to_regprocedure('design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)') IS NULL THEN
    RAISE EXCEPTION 'One or more expected v0.9 functions are missing; do not apply this patch';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'design'
      AND table_name = 'event_map_version'
      AND column_name = 'updated_at'
  ) THEN
    RAISE EXCEPTION 'Expected design.event_map_version.updated_at column is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'design'
      AND table_name = 'routing_path'
      AND column_name = 'updated_at'
  ) THEN
    RAISE EXCEPTION 'Expected design.routing_path.updated_at column is missing';
  END IF;
END;
$preflight$;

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
