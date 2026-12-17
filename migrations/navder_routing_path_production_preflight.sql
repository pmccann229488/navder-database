-- Navder Routing Path production preflight — READ ONLY
-- Run against production database `navder` before preparing/applying the deployment.
-- This script makes no database changes.

SELECT current_database() AS database_name,
       current_user AS connected_role,
       current_setting('server_version') AS server_version,
       current_setting('transaction_isolation') AS transaction_isolation;

-- Required application and executor roles; absent roles remain visible as NULL.
SELECT wanted.rolname AS expected_role,
       r.rolcanlogin,
       r.rolsuper,
       r.rolcreaterole,
       r.rolcreatedb,
       r.rolreplication,
       r.rolbypassrls
FROM (VALUES
  ('navder_studio_design_rw'),
  ('navder_studio_approval_executor'),
  ('navder_studio_control'),
  ('navder_geospatial_admin_rw'),
  ('navder_asset_pipeline_rw')
) AS wanted(rolname)
LEFT JOIN pg_roles r ON r.rolname = wanted.rolname
ORDER BY wanted.rolname;

-- Existing new objects: all seven should be absent before a first deployment.
SELECT object_name,
       to_regclass('design.' || object_name) AS existing_relation
FROM (VALUES
  ('routing_path'),
  ('routing_path_path'),
  ('routing_path_brand_asset'),
  ('accessibility_criterion'),
  ('routing_path_accessibility_assessment'),
  ('routing_path_accessibility_result'),
  ('routing_path_accessibility_evidence')
) AS wanted(object_name)
ORDER BY object_name;

-- Relevant baseline relations and columns.
SELECT table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'design'
  AND (
    (table_name = 'zone_connector' AND column_name IN
      ('event_map_version_id','zone_id','zone_connector_id'))
    OR (table_name = 'event_map_version' AND column_name IN
      ('event_map_id','event_map_version_id','status','updated_at'))
    OR (table_name = 'map_component_identity' AND column_name IN
      ('event_map_id','map_component_identity_id','component_type','stable_key'))
  )
ORDER BY table_name, ordinal_position;

-- Current Zone Connector constraints and indexes.
SELECT con.conname,
       con.contype,
       con.convalidated,
       pg_get_constraintdef(con.oid) AS definition
FROM pg_constraint con
JOIN pg_class rel ON rel.oid = con.conrelid
JOIN pg_namespace ns ON ns.oid = rel.relnamespace
WHERE ns.nspname = 'design'
  AND rel.relname = 'zone_connector'
ORDER BY con.conname;

SELECT indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'design'
  AND tablename = 'zone_connector'
ORDER BY indexname;

-- Required unique-key preflight: must return zero rows before adding the key.
SELECT event_map_version_id, zone_id, zone_connector_id, count(*) AS duplicate_count
FROM design.zone_connector
GROUP BY event_map_version_id, zone_id, zone_connector_id
HAVING count(*) > 1
ORDER BY event_map_version_id, zone_id, zone_connector_id;

-- Existing related functions or triggers that could collide with deployment.
SELECT p.oid::regprocedure AS function_signature,
       pg_get_userbyid(p.proowner) AS function_owner,
       p.prosecdef AS security_definer
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'design'
  AND p.proname IN (
    'guard_routing_path_content_editable',
    'enforce_event_map_version_content_editable_by_version',
    'guard_routing_path_accessibility_result',
    'guard_routing_path_accessibility_evidence',
    'create_routing_path_accessibility_assessment',
    'complete_routing_path_accessibility_assessment',
    'review_routing_path_accessibility_assessment'
  )
ORDER BY p.proname, p.oid::regprocedure::text;

-- Relevant role membership paths. Empty result is expected if roles are not
-- members of one another; inspect all returned rows before deployment.
SELECT member_role.rolname AS member_role,
       granted_role.rolname AS granted_role,
       am.admin_option
FROM pg_auth_members am
JOIN pg_roles member_role ON member_role.oid = am.member
JOIN pg_roles granted_role ON granted_role.oid = am.roleid
WHERE member_role.rolname IN
        ('navder_studio_design_rw','navder_studio_approval_executor')
   OR granted_role.rolname IN
        ('navder_studio_design_rw','navder_studio_approval_executor')
ORDER BY member_role.rolname, granted_role.rolname;
