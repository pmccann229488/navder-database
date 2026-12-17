# Navder Routing Path + Accessibility — DBA Security Addendum v0.10

## Status

This is a security-hardening addendum for the v0.9 candidate already installed in `navder_migration_test`.

- It is **not** a replacement full-schema migration.
- It does not create or drop tables, columns, constraints, indexes or data.
- It does not change production.
- It has not been executed or PostgreSQL-tested by the assistant.
- The user must review the SQL before running it.
- The patch is transactional and is designed to roll back as a unit on error.

## Why v0.10 is required

The v0.9 verification showed that the three lifecycle `SECURITY DEFINER` functions were owned by the superuser login `user`. The intended executor role, `navder_studio_approval_executor`, is a `NOLOGIN`, non-superuser role with no memberships involving the Studio API login.

The privilege inspection also showed that the Studio API role had no direct privileges on the seven new tables. The v0.9 trigger functions that lock parent rows were `SECURITY INVOKER`. Giving the Studio API UPDATE privileges on Event Map Version or assessment rows merely to permit `SELECT ... FOR SHARE/UPDATE` would unnecessarily broaden its direct write powers.

## v0.10 changes

The patch converts these four trigger functions to `SECURITY DEFINER`:

1. `design.guard_routing_path_content_editable()`
2. `design.enforce_event_map_version_content_editable_by_version()`
3. `design.guard_routing_path_accessibility_result()`
4. `design.guard_routing_path_accessibility_evidence()`

It transfers ownership of those four functions and the three lifecycle functions to `navder_studio_approval_executor`:

- `design.create_routing_path_accessibility_assessment(bigint,bigint,bigint)`
- `design.complete_routing_path_accessibility_assessment(bigint,bigint,bigint,text)`
- `design.review_routing_path_accessibility_assessment(bigint,bigint,bigint,text,text)`

All seven functions use `search_path = pg_catalog, pg_temp`; table references in their bodies are schema-qualified.

The trigger functions are not granted to PUBLIC. They remain callable through their attached triggers. The three lifecycle functions are executable by `navder_studio_design_rw` only among the known application roles.

## Executor privilege model

The executor receives:

- `USAGE` on schema `design`.
- `SELECT` on Event Map Version, Routing Path, accessibility criterion, assessment, result and evidence.
- Column-level `UPDATE(updated_at)` on `event_map_version` and `routing_path`. This satisfies PostgreSQL's UPDATE privilege requirement for the row-locking SELECT clauses without granting permission to change Event Map Version status or ordinary Routing Path fields.
- Column-level `INSERT` on the four assessment fields used by the create wrapper.
- Column-level `UPDATE` on assessment lifecycle and metadata fields used by the complete/review wrappers and predecessor-supersession trigger.
- No assessment DELETE, no result/evidence DML, no schema CREATE after the ownership transfer, no login and no superuser powers.

The patch temporarily grants `CREATE` on schema `design` to the executor solely for the `ALTER FUNCTION ... OWNER TO` operations, then revokes it in the same transaction.

Identity columns are left to their table identity definitions; no sequence grant is included.

## Studio API privilege model

`navder_studio_design_rw` receives:

| Object | Privileges |
|---|---|
| `routing_path` | SELECT, INSERT, UPDATE, DELETE |
| `routing_path_path` | SELECT, INSERT, UPDATE, DELETE |
| `routing_path_brand_asset` | SELECT, INSERT, UPDATE, DELETE |
| `accessibility_criterion` | SELECT |
| `routing_path_accessibility_assessment` | SELECT only |
| `routing_path_accessibility_result` | SELECT, INSERT, UPDATE, DELETE |
| `routing_path_accessibility_evidence` | SELECT, INSERT, UPDATE, DELETE |
| `map_component_identity` | SELECT only |
| Three assessment lifecycle functions | EXECUTE |

The existing generic `enforce_versioned_map_component()` trigger remains SECURITY INVOKER. The Studio API therefore receives SELECT on `map_component_identity`, but no write privileges on that identity table.

The Studio API receives no direct INSERT, UPDATE or DELETE on assessment rows. It must use the three lifecycle functions. Result and evidence writes remain direct application DML but are constrained by the SECURITY DEFINER row-locking trigger guards and the existing lifecycle validation logic.

No grant is made to `navder_studio_control`, `navder_geospatial_admin_rw` or `navder_asset_pipeline_rw` for the new application-facing tables or lifecycle functions.

## Important privilege detail

PostgreSQL requires UPDATE privilege on at least one column of a table for `SELECT ... FOR SHARE` and `SELECT ... FOR UPDATE`. The executor is therefore granted UPDATE only on `updated_at` for Event Map Version and Routing Path, and the exact assessment lifecycle columns needed by its functions. In particular, it is **not** granted UPDATE on `event_map_version.status`.

The executor is NOLOGIN and has no membership path to the Studio API role. This reduces the exposure of those narrowly granted column privileges.

## Run order

1. Keep the current v0.9 candidate in `navder_migration_test`; do not rerun the v0.9 DDL.
2. Review `navder_routing_accessibility_dba_security_patch_v0_10.sql`.
3. If approved, run it only against `navder_migration_test` using the command printed in its header.
4. Run `navder_routing_accessibility_dba_verification_v0_10.sql`.
5. Review all output. Expected: all seven functions owned by the NOLOGIN executor, all SECURITY DEFINER, safe search path; Studio API access matches the matrix; no direct assessment DML; no PUBLIC table/function execute; executor cannot update Event Map Version status.
6. Then run the v0.9 behavioural tests and the separate two-session concurrency tests, including tests performed under the actual Studio API role.

## Not yet verified

The patch has not been run against PostgreSQL here. The following remain outstanding:

- PostgreSQL execution/syntax confirmation of the patch.
- Effective privilege verification after patch execution.
- Runtime tests proving Studio API DML invokes the trigger functions successfully under the executor's privileges.
- Runtime tests proving lifecycle wrappers work as `navder_studio_design_rw`.
- Negative tests proving direct assessment DML and unauthorized function execution fail.
- Two-session concurrency tests for Event Map Version content writes and assessment/result/evidence lifecycle locking.
- Any target production role/grant review. Production remains untouched.

Do not describe v0.10 as implemented or tested until those checks have actually passed.
