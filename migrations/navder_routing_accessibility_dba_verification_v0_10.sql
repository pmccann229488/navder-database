/*
Navder Routing Path + Accessibility — v0.10 SECURITY VERIFICATION
Read-only. Run after the v0.10 security patch has been approved and applied.
Target: navder_migration_test only.
*/

BEGIN TRANSACTION READ ONLY;

SELECT current_database() AS database_name,
       current_user AS connected_role,
       current_setting('server_version') AS server_version,
       current_setting('transaction_isolation') AS transaction_isolation;

-- Executor and application role attributes.
SELECT rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb,
       rolcanlogin, rolreplication, rolbypassrls
FROM pg_roles
WHERE rolname IN (
  'navder_studio_approval_executor',
  'navder_studio_design_rw'
)
ORDER BY rolname;

-- All seven SECURITY DEFINER functions must be owned by the restricted executor.
SELECT p.oid::regprocedure AS function_signature,
       owner.rolname AS function_owner,
       owner.rolcanlogin AS owner_can_login,
       owner.rolsuper AS owner_is_superuser,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       p.proacl AS function_acl
FROM pg_proc p
JOIN pg_roles owner ON owner.oid = p.proowner
WHERE p.oid IN (
  'design.guard_routing_path_content_editable()'::regprocedure,
  'design.enforce_event_map_version_content_editable_by_version()'::regprocedure,
  'design.guard_routing_path_accessibility_result()'::regprocedure,
  'design.guard_routing_path_accessibility_evidence()'::regprocedure,
  'design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)'::regprocedure,
  'design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)'::regprocedure,
  'design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)'::regprocedure
)
ORDER BY p.oid::regprocedure::text;

-- Confirm the application role's intended table permissions.
SELECT c.relname AS table_name,
       has_table_privilege('navder_studio_design_rw', c.oid, 'SELECT') AS can_select,
       has_table_privilege('navder_studio_design_rw', c.oid, 'INSERT') AS can_insert,
       has_table_privilege('navder_studio_design_rw', c.oid, 'UPDATE') AS can_update,
       has_table_privilege('navder_studio_design_rw', c.oid, 'DELETE') AS can_delete,
       has_table_privilege('navder_studio_design_rw', c.oid, 'TRUNCATE') AS can_truncate
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'design'
  AND c.relname IN (
    'routing_path',
    'routing_path_path',
    'routing_path_brand_asset',
    'accessibility_criterion',
    'routing_path_accessibility_assessment',
    'routing_path_accessibility_result',
    'routing_path_accessibility_evidence'
  )
  AND c.relkind IN ('r','p')
ORDER BY c.relname;

-- The generic identity trigger is invoker-security; Studio gets SELECT only.
SELECT
  has_table_privilege('navder_studio_design_rw',
                      'design.map_component_identity', 'SELECT') AS identity_select,
  has_table_privilege('navder_studio_design_rw',
                      'design.map_component_identity', 'INSERT') AS identity_insert,
  has_table_privilege('navder_studio_design_rw',
                      'design.map_component_identity', 'UPDATE') AS identity_update,
  has_table_privilege('navder_studio_design_rw',
                      'design.map_component_identity', 'DELETE') AS identity_delete;

-- Executor privileges. UPDATE is deliberately column-limited on the two
-- parent tables solely to permit SELECT FOR UPDATE / SELECT FOR SHARE locking.
SELECT
  has_table_privilege('navder_studio_approval_executor',
                      'design.event_map_version', 'SELECT') AS event_version_select,
  has_column_privilege('navder_studio_approval_executor',
                       'design.event_map_version', 'updated_at', 'UPDATE') AS event_version_updated_at_update,
  has_column_privilege('navder_studio_approval_executor',
                       'design.event_map_version', 'status', 'UPDATE') AS event_version_status_update,
  has_table_privilege('navder_studio_approval_executor',
                      'design.routing_path', 'SELECT') AS routing_path_select,
  has_column_privilege('navder_studio_approval_executor',
                       'design.routing_path', 'updated_at', 'UPDATE') AS routing_path_updated_at_update,
  has_table_privilege('navder_studio_approval_executor',
                      'design.accessibility_criterion', 'SELECT') AS criterion_select,
  has_table_privilege('navder_studio_approval_executor',
                      'design.routing_path_accessibility_assessment', 'SELECT') AS assessment_select,
  has_table_privilege('navder_studio_approval_executor',
                      'design.routing_path_accessibility_assessment', 'INSERT') AS assessment_insert_table_level,
  has_column_privilege('navder_studio_approval_executor',
                       'design.routing_path_accessibility_assessment',
                       'event_map_version_id', 'INSERT') AS assessment_insert_version_column,
  has_column_privilege('navder_studio_approval_executor',
                       'design.routing_path_accessibility_assessment',
                       'assessment_status', 'UPDATE') AS assessment_status_update,
  has_table_privilege('navder_studio_approval_executor',
                      'design.routing_path_accessibility_result', 'SELECT') AS result_select,
  has_table_privilege('navder_studio_approval_executor',
                      'design.routing_path_accessibility_evidence', 'SELECT') AS evidence_select,
  has_schema_privilege('navder_studio_approval_executor',
                       'design', 'CREATE') AS design_schema_create;

-- Application role must be able to execute the wrappers; PUBLIC must not.
SELECT p.oid::regprocedure AS function_signature,
       has_function_privilege('navder_studio_design_rw', p.oid, 'EXECUTE') AS studio_can_execute,
       EXISTS (
         SELECT 1
         FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
         WHERE a.grantee = 0
           AND a.privilege_type = 'EXECUTE'
       ) AS public_can_execute
FROM pg_proc p
WHERE p.oid IN (
  'design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)'::regprocedure,
  'design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)'::regprocedure,
  'design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)'::regprocedure
)
ORDER BY p.oid::regprocedure::text;

-- Trigger functions must remain attached to the expected tables.
SELECT n.nspname AS table_schema,
       c.relname AS table_name,
       t.tgname AS trigger_name,
       p.oid::regprocedure AS trigger_function,
       p.prosecdef AS trigger_function_security_definer,
       pg_get_userbyid(p.proowner) AS trigger_function_owner
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_proc p ON p.oid = t.tgfoid
WHERE NOT t.tgisinternal
  AND n.nspname = 'design'
  AND t.tgname IN (
    'routing_path_event_map_version_content_guard',
    'routing_path_path_event_map_version_content_guard',
    'routing_path_brand_asset_event_map_version_content_guard',
    'routing_path_accessibility_result_lifecycle_guard',
    'routing_path_accessibility_evidence_lifecycle_guard'
  )
ORDER BY c.relname, t.tgname;

-- No direct assessment-table DML for application/infrastructure roles.
SELECT rolname,
       has_table_privilege(rolname,
         'design.routing_path_accessibility_assessment', 'INSERT') AS can_insert,
       has_table_privilege(rolname,
         'design.routing_path_accessibility_assessment', 'UPDATE') AS can_update,
       has_table_privilege(rolname,
         'design.routing_path_accessibility_assessment', 'DELETE') AS can_delete
FROM pg_roles
WHERE rolname IN (
  'navder_studio_design_rw',
  'navder_studio_control',
  'navder_geospatial_admin_rw',
  'navder_asset_pipeline_rw'
)
ORDER BY rolname;

-- Confirm no PUBLIC table privileges on the seven newly introduced tables.
SELECT c.relname AS table_name,
       a.privilege_type
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(
  COALESCE(c.relacl, acldefault('r', c.relowner))
) a
WHERE n.nspname = 'design'
  AND c.relname IN (
    'routing_path',
    'routing_path_path',
    'routing_path_brand_asset',
    'accessibility_criterion',
    'routing_path_accessibility_assessment',
    'routing_path_accessibility_result',
    'routing_path_accessibility_evidence'
  )
  AND a.grantee = 0
ORDER BY c.relname, a.privilege_type;

COMMIT;
