/*
Navder Routing Path + Accessibility Assessment — v0.9 read-only DBA verification
Run against the intended test database before migration execution.

This file is READ ONLY. It does not create/alter objects, change grants, or
modify role memberships. Run it against the disposable test database after
the v0.9 candidate DDL has been installed there. The Zone Connector duplicate
preflight is also present at the start of the migration and can be run
independently before installation. Capture the complete output for DBA review.

Example:
  psql -X -v ON_ERROR_STOP=1 -d navder_migration_test \
    -f navder_routing_accessibility_dba_verification_v0_9.sql
*/

\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;

-- 1. Target identity and PostgreSQL version.
SELECT current_database() AS database_name,
       current_user AS connected_role,
       current_setting('server_version') AS server_version,
       current_setting('transaction_isolation') AS transaction_isolation;

-- 2. Zone Connector duplicate preflight for the proposed composite unique key.
-- Must return zero rows.
SELECT event_map_version_id, zone_id, zone_connector_id, count(*) AS duplicate_count
FROM design.zone_connector
GROUP BY event_map_version_id, zone_id, zone_connector_id
HAVING count(*) > 1
ORDER BY event_map_version_id, zone_id, zone_connector_id;

-- 3. Confirm the expected existing primary/unique keys on Zone Connector.
SELECT c.conname,
       c.contype,
       pg_get_constraintdef(c.oid) AS definition,
       c.convalidated
FROM pg_constraint c
WHERE c.conrelid = 'design.zone_connector'::regclass
  AND c.contype IN ('p','u')
ORDER BY c.conname;

-- 4. Confirm ROUTING_PATH is compatible with the generic component trigger.
SELECT pg_get_functiondef('design.enforce_versioned_map_component()'::regprocedure)
       AS generic_component_trigger_definition;

SELECT c.conname, pg_get_constraintdef(c.oid) AS definition
FROM pg_constraint c
WHERE c.conrelid = 'design.map_component_identity'::regclass
ORDER BY c.conname;

-- 5. Function owner, SECURITY DEFINER flag, configured search_path and ACL.
SELECT p.oid::regprocedure AS function_signature,
       pg_get_userbyid(p.proowner) AS function_owner,
       owner_role.rolcanlogin AS owner_can_login,
       owner_role.rolsuper AS owner_is_superuser,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       p.proacl AS raw_acl
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
JOIN pg_roles owner_role ON owner_role.oid = p.proowner
WHERE n.nspname = 'design'
  AND p.proname IN (
    'create_routing_path_accessibility_assessment',
    'complete_routing_path_accessibility_assessment',
    'review_routing_path_accessibility_assessment'
  )
ORDER BY p.proname;

-- 6. Expanded function ACL entries. Grantee OID 0 means PUBLIC.
SELECT p.oid::regprocedure AS function_signature,
       CASE WHEN acl.grantee = 0 THEN 'PUBLIC'
            ELSE pg_get_userbyid(acl.grantee) END AS grantee,
       pg_get_userbyid(acl.grantor) AS grantor,
       acl.privilege_type,
       acl.is_grantable
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN LATERAL aclexplode(
  COALESCE(p.proacl, acldefault('f', p.proowner))
) AS acl
WHERE n.nspname = 'design'
  AND p.proname IN (
    'create_routing_path_accessibility_assessment',
    'complete_routing_path_accessibility_assessment',
    'review_routing_path_accessibility_assessment'
  )
ORDER BY p.oid, grantee, acl.privilege_type;

-- 7. Role memberships. This reports all direct membership edges; inspect
-- inherited membership chains, ADMIN/SET options and any role inheritance
-- attributes before deciding whether a grant can be bypassed.
SELECT granted.rolname AS granted_role,
       member.rolname AS member_role,
       grantor.rolname AS grantor_role,
       m.admin_option,
       member.rolinherit AS member_role_inherits
FROM pg_auth_members m
JOIN pg_roles granted ON granted.oid = m.roleid
JOIN pg_roles member ON member.oid = m.member
JOIN pg_roles grantor ON grantor.oid = m.grantor
ORDER BY granted_role, member_role;

-- Recursive membership paths, showing indirect membership as well as direct
-- grants. Review every path from an application/login role to an executor or
-- other role with assessment-table or function privileges.
WITH RECURSIVE membership_paths(member_oid, granted_role_oid, depth, role_path) AS (
  SELECT m.member, m.roleid, 1, ARRAY[m.member, m.roleid]::oid[]
  FROM pg_auth_members m
  UNION ALL
  SELECT mp.member_oid, m.roleid, mp.depth + 1, mp.role_path || m.roleid
  FROM membership_paths mp
  JOIN pg_auth_members m ON m.member = mp.granted_role_oid
  WHERE NOT m.roleid = ANY(mp.role_path)
)
SELECT member_role.rolname AS starting_member,
       granted_role.rolname AS inherited_role,
       mp.depth,
       mp.role_path
FROM membership_paths mp
JOIN pg_roles member_role ON member_role.oid = mp.member_oid
JOIN pg_roles granted_role ON granted_role.oid = mp.granted_role_oid
ORDER BY starting_member, mp.depth, inherited_role;

-- 8. Effective table privileges for every login and non-login role on the
-- assessment tables. True values require explanation and must match the
-- approved Studio API/executor privilege design.
WITH target_roles AS (
  SELECT oid, rolname
  FROM pg_roles
)
SELECT r.rolname,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_assessment', 'INSERT') AS can_insert_assessment,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_assessment', 'UPDATE') AS can_update_assessment,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_assessment', 'DELETE') AS can_delete_assessment,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_result', 'INSERT') AS can_insert_result,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_result', 'UPDATE') AS can_update_result,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_result', 'DELETE') AS can_delete_result,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_evidence', 'INSERT') AS can_insert_evidence,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_evidence', 'UPDATE') AS can_update_evidence,
       has_table_privilege(r.oid, 'design.routing_path_accessibility_evidence', 'DELETE') AS can_delete_evidence
FROM target_roles r
ORDER BY r.rolname;

-- 9. Effective function EXECUTE privileges for every database role.
SELECT r.rolname,
       p.oid::regprocedure AS function_signature,
       has_function_privilege(r.oid, p.oid, 'EXECUTE') AS can_execute
FROM pg_roles r
CROSS JOIN pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'design'
  AND p.proname IN (
    'create_routing_path_accessibility_assessment',
    'complete_routing_path_accessibility_assessment',
    'review_routing_path_accessibility_assessment'
  )
ORDER BY r.rolname, p.oid;

-- 10. Required baseline component-type mechanism. This reports whether any
-- constraint explicitly restricts component_type; the supplied 16 December
-- baseline uses a nonblank check and the generic trigger compares TG_ARGV.
SELECT c.conname, pg_get_constraintdef(c.oid) AS definition
FROM pg_constraint c
WHERE c.conrelid = 'design.map_component_identity'::regclass
ORDER BY c.conname;

COMMIT;
