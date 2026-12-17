# Navder Routing Path + Accessibility Assessment — DBA review specification v0.9

**Status:** DBA review draft only. Not an approved or executable migration. No database changes have been made. v0.9 retains the seven-table model and v0.8 Routing Path primary-key immutability correction. It tightens SECURITY DEFINER search paths, corrects the behavioural test fixture ID selection, adds a read-only DBA verification pack, and defers full Routing Path validation to the future Navder Studio Refresh Validation workflow.

**Baseline:** `navder_schema_20261216(1).sql` and `navder_studio_schema_20261216(1).sql` (16 December 2026 extracts), DBA review v0.6 and the decisions confirmed in this discussion.

**Baseline identity:** the DBA review refers to these same extracts with `(2)` filename suffixes. Per the prior clarification, the `(1)` and `(2)` names refer to the same supplied schema extracts; the files available in this working set are named `(1)`. SHA-256 of the actual files used here:
- `navder_schema_20261216(1).sql`: `f4bd96520e452d78f214eff06ae5a4c34710db7e3e7f83c1b9e1ac1651d01d6f`
- `navder_studio_schema_20261216(1).sql`: `56963c04dba0bbcad3472b74571ae931df98cb7b061a4bb9fbd184fffad2a36e`

## 1. Purpose and retained model

The seven-table model remains:

1. `design.routing_path`
2. `design.routing_path_path`
3. `design.routing_path_brand_asset`
4. `design.accessibility_criterion`
5. `design.routing_path_accessibility_assessment`
6. `design.routing_path_accessibility_result`
7. `design.routing_path_accessibility_evidence`

A Routing Path is a named and coloured navigation offering within one Zone. It has one start Zone Connector and one typed endpoint (Zone Connector, Terminus or Junction). It identifies an eligible set of existing physical `design.path` rows; it is not an ordered route. Navigation Core remains the route-calculation authority. A physical Path may be shared by multiple Routing Paths. `design.traversal_path` remains unchanged.

Existing Path direction, Path Segment direction, navigation levels and transition models remain authoritative. No second direction model or transition association model is introduced.

Routing Path names are unique within the same Zone and Event Map Version, case-insensitively and after trimming only leading/trailing ASCII space (U+0020), horizontal tab (U+0009), carriage return (U+000D) and line feed (U+000A). Internal whitespace is preserved. Vertical tab, form feed and other Unicode whitespace are not trimmed.

## 2. Accessibility policy — permanent characteristics only

The Accessibility Assessment evaluates permanent physical characteristics only, such as width, gradient, steps/stairs, ramps and permanent surface construction/material.

It does **not** assess temporary or weather-dependent surface condition. No `SURFACE_CONDITION` criterion is to be added by this work. Snow, ice, mud, flooding, temporary obstruction and temporary slipperiness are outside this feature and may be addressed by a future operational-condition feature.

A survey is optional. Results may be based on `NETWORK_ATTRIBUTES`, `SURVEY` or `MANUAL_REVIEW`. The absence of a formal survey must not prevent assessment, completion or review.

Criterion outcomes remain `MEETS`, `DOES_NOT_MEET`, `UNVERIFIED` and `NOT_APPLICABLE`. `UNVERIFIED` is a valid recorded unknown: neither pass nor failure. `NOT_APPLICABLE` requires a nonblank explanation. An assessment may be reviewed when every active criterion at review time has a recorded result; `UNVERIFIED` satisfies completeness but is not treated as `MEETS`.

No aggregate `ACCESSIBLE` / `NOT_ACCESSIBLE` qualification is introduced by this schema change. This is not a certification or guarantee of event-day conditions.

## 2.1 Event Map Version content-write/lifecycle concurrency

The 16 December baseline's `design.enforce_event_map_version_content_editable()` reads Event Map Version status without taking a row lock. The existing `design.enforce_event_map_version_lifecycle()` controls status transitions but does not itself serialize those transitions against concurrent inserts/updates/deletes in child content tables. Therefore the baseline functions alone do not prove that a content write which observed `DRAFT` cannot commit after a concurrent transition to `IN_REVIEW`.

v0.7 closes this race for the three Routing Path authored-content tables without modifying the shared Navder guard or existing lifecycle function:

- `design.routing_path` uses `design.guard_routing_path_content_editable()`.
- `design.routing_path_path` and `design.routing_path_brand_asset` use `design.enforce_event_map_version_content_editable_by_version()`.
- Each guard selects the owning `design.event_map_version` row `FOR SHARE` before accepting the write and requires status `DRAFT`.
- `FOR SHARE` conflicts with the row lock acquired by the Event Map Version status `UPDATE`. Concurrent content writers can share the lock; a lifecycle transition must wait for them. If the lifecycle transition obtains its row lock first, the content writer waits and then observes the committed non-DRAFT status under `READ COMMITTED` and is rejected.

The route-specific `routing_path` guard preserves the protections previously supplied by the generic guard: it prevents Event Map/Event Map Version reassignment and changes to `map_component_identity_id`, while also locking the version row. The separate `routing_path_version_ownership_guard` continues to validate the `ROUTING_PATH` component identity. It also rejects any UPDATE for which `NEW.routing_path_id IS DISTINCT FROM OLD.routing_path_id`; the Routing Path primary key is a stable component identifier and cannot be changed even while the Event Map Version remains `DRAFT` and the row has no dependent records.

**Transaction isolation:** the supported Studio API workflow is `READ COMMITTED`. At `REPEATABLE READ` or `SERIALIZABLE`, PostgreSQL may abort a waiting transaction with a serialization failure; the caller must retry the whole transaction rather than allow a stale-DRAFT write. DBA must verify this behaviour on the target PostgreSQL version.

Required two-session tests are specified in the SQL comments and test checklist. They must cover both lock winners and all three authored-content tables. This protocol applies only to the new Routing Path tables; it does not silently modify the existing shared content guard used by other Navder tables.

## 2.1 Accessibility criterion version policy

**Confirmed design rule for v0.6:** there may be **at most one active version of a given exact criterion code** at any time. Retired versions remain in the catalogue for historical interpretation of existing assessments. A changed definition receives a new `version_number`; the previous active row is retired and the replacement version is activated.

The database enforces this with a partial unique index on `accessibility_criterion(code) WHERE is_active`. The code comparison is exact and case-sensitive, matching the existing `UNIQUE (code, version_number)` identifier model; this change does not introduce case-folding or whitespace normalisation for criterion codes.

To introduce a replacement version, the catalogue maintenance transaction must retire the existing active version first and then insert the new active version, within the same transaction. Attempting to insert a second active row for the same exact code before retiring the current version is rejected by the unique index. The transaction either commits both changes or neither. Concurrent attempts are also constrained by the unique index.

Historical criterion rows are not deleted or rewritten. Existing assessment results continue to reference the exact criterion-version row used when the assessment was made.

## 3. Assessment lifecycle is independent of map authoring lifecycle

**Confirmed policy:** Navder staff may create, complete and review an Accessibility Assessment after the associated Event Map Version has been approved or published.

The Routing Path and map content remain protected by the existing Event Map Version content guard. Assessment records are not authored map content and must not inherit the draft-only content restriction.

| Assessment state | Required metadata | Permitted operations |
|---|---|---|
| `DRAFT` | No assessed or reviewed metadata | Edit results; add/delete evidence; add evidence as `PENDING`; complete assessment |
| `COMPLETED` | `assessed_at`, `assessed_by_subject` | Results locked; evidence reference locked; pending evidence may be verified/rejected; review assessment |
| `REVIEWED` | Assessor and reviewer metadata | Immutable reviewed record |
| `SUPERSEDED` | Assessor and reviewer metadata retained | Historical record; no content changes |

The normal lifecycle is `DRAFT -> COMPLETED -> REVIEWED`. `REVIEWED -> SUPERSEDED` occurs only when its explicitly linked replacement has become `REVIEWED`.

### 3.1 Evidence must be terminal before review

The `COMPLETED -> REVIEWED` transition must be rejected if **any evidence item associated with any result in that assessment remains `PENDING`**. Both `VERIFIED` and `REJECTED` are terminal evidence states and satisfy this lifecycle requirement. A rejected evidence item remains part of the record; rejection does not silently delete it.

This prevents an assessment becoming immutable while evidence is permanently stranded in `PENDING`.

### 3.2 Result/evidence concurrency

Every result/evidence insert, update or delete locks the owning assessment row using `SELECT ... FOR UPDATE` before checking its state. The assessment transition itself locks the same row. This serializes child writes against completion/review and makes the completeness and pending-evidence checks stable.

Evidence URI, checksum and capture/recording metadata are immutable after insertion. Verification is one-way `PENDING -> VERIFIED` or `PENDING -> REJECTED`, with verifier/time metadata, before assessment review.

### 3.3 Criterion catalogue concurrency

A criterion catalogue change must not race with an assessment review's completeness check. The assessment lifecycle uses a relation-level lock protocol on `design.accessibility_criterion`:

- Catalogue `INSERT`, `UPDATE` and `DELETE` operations take `ROW EXCLUSIVE` on the criterion table (PostgreSQL's normal DML table lock; the draft also makes this explicit in a trigger).
- The `COMPLETED -> REVIEWED` transition takes `SHARE` on the same table **before** reading the active criteria.
- `SHARE` conflicts with `ROW EXCLUSIVE`, so a review waits for an in-flight catalogue mutation, and catalogue mutations wait while a review is in progress. The lock remains held until transaction end.
- Review and catalogue maintenance must use PostgreSQL `READ COMMITTED` isolation so the criterion queries following lock acquisition see a catalogue mutation that committed while the review was waiting. Catalogue mutation and assessment review must not be combined in one transaction.

The DBA must confirm this lock protocol and transaction-isolation requirement against the target PostgreSQL version and application transaction management. If the application requires `REPEATABLE READ`, the implementation must instead provide an equivalent snapshot-safe serialization strategy; the draft must not silently assume advisory locks solve snapshot visibility.

A review is explicitly rejected when **zero active criteria** exist. This is a deliberate safeguard: an empty catalogue must not produce a technically complete but meaningless reviewed assessment.

### 3.4 Review and replacement serialization — route row must be locked first

v0.4 had a lock-order inversion: replacement INSERT locked the predecessor assessment, while review's UPDATE implicitly locked its target assessment before the trigger acquired the Routing Path row. That can deadlock when one transaction holds the predecessor and another holds the Routing Path.

A row-level `BEFORE UPDATE` trigger cannot solve this by itself: PostgreSQL has already acquired the target assessment tuple lock before invoking that row trigger. Therefore, merely adding a Routing Path `FOR UPDATE` to the trigger does not make the Routing Path the first lock.

The draft retains controlled `SECURITY DEFINER` lifecycle entry points:

- `design.create_routing_path_accessibility_assessment(...)`
- `design.complete_routing_path_accessibility_assessment(...)`
- `design.review_routing_path_accessibility_assessment(...)`

Each function first locks the owning `design.routing_path` row with `FOR UPDATE`, then locks the target/predecessor assessment rows as required. The review function then updates the assessment; the existing row trigger performs catalogue completeness, pending-evidence and replacement checks while the Routing Path lock is already held. The replacement INSERT trigger also follows Routing Path first, predecessor second.

**Privilege enforcement is essential:** the DBA must assign these `SECURITY DEFINER` functions to a dedicated least-privilege `NOLOGIN` executor role; revoke direct assessment-table `INSERT`, `UPDATE` and `DELETE` from application roles; revoke function execution from `PUBLIC`; and grant only the required function `EXECUTE` privileges to the trusted Studio API database role. Audit inherited role memberships so no application role can bypass the wrappers. The precise role mapping must be confirmed against the target database; this draft does not guess or change existing role grants.

Expected lock order:

- Create/replacement: Routing Path row -> optional predecessor assessment row -> INSERT new DRAFT.
- Complete: Routing Path row -> target assessment row.
- Review: Routing Path row -> target assessment row -> criterion catalogue `SHARE` lock -> current reviewed predecessor row, if any.
- Result/evidence child writes: owning assessment row only; they do not subsequently request the Routing Path row, avoiding a reverse lock dependency.

The row-level review trigger's Routing Path lock is now re-entrant; the wrapper has acquired it before the UPDATE. The DBA must verify this privilege boundary and run the exact two-session deadlock scenario in the concurrency suite. Direct SQL status updates by application roles must fail; the wrapper functions must succeed.

### 3.5 Explicit replacement chain

A replacement assessment contains `supersedes_accessibility_assessment_id`, referencing a previously `REVIEWED` assessment for the same Routing Path and Event Map Version. A predecessor may have only one direct successor. The next review must explicitly supersede the one current `REVIEWED` assessment. When the replacement transitions to `REVIEWED`, the predecessor is automatically transitioned to `SUPERSEDED` in the same database transaction. The prior assessment and its evidence remain available as history.

A new Event Map Version requires a new assessment. Results/evidence are not copied forward.

### 3.6 Exact Routing Path name normalisation

The unique index and nonblank check use the same expression: `lower(btrim(name, E' \t\r\n'))`. This trims only four ASCII characters from the beginning and end: ordinary space, horizontal tab, carriage return and line feed. It does not trim vertical tab, form feed, non-breaking space or other Unicode whitespace. Internal whitespace is not collapsed or changed. The DBA must confirm this exact behaviour is the intended interpretation of the naming rule; the index, check and verification query must use the identical expression.

## 4. Earlier DBA findings — current treatment in v0.9

| DBA finding | Current treatment | Status |
|---|---|---|
| Pending evidence can survive assessment review | Review counts associated `PENDING` evidence and rejects if count is non-zero; `VERIFIED` and `REJECTED` are terminal | Addressed in draft; concurrency test required |
| Criterion catalogue can change during review | Criterion writes take `ROW EXCLUSIVE`; review takes `SHARE` on the same table before reading criteria | Addressed in draft; DBA must confirm isolation/lock behaviour |
| Multiple active versions of one criterion code | Partial unique index permits at most one active row per exact `code`; historical versions remain retired | Retained in v0.7; DBA to verify index and maintenance transaction |
| Replacement INSERT/review lock-order inversion | Route-first controlled lifecycle functions; direct application DML must be revoked | Addressed in design; DBA privilege and concurrency tests required |
| Zero active criteria could produce empty review | Explicitly reject review if active criterion count is zero | Addressed in draft |
| Full Routing Path validation workflow | Deferred to Navder Studio Refresh Validation against the current Event Map Version; no attestation or database gate in this migration | Out of scope for this migration |
| Structured measurements not represented | Deferred; the current draft retains outcome/source/notes | Open design decision |
| Assessment primary key could be changed by UPDATE | Lifecycle trigger rejects changes to `accessibility_assessment_id` | Corrected in v0.7 draft; behavioural test required |
| Event Map Version status transition could race authored-content write | All three Routing Path authored-content guards take `FOR SHARE` on the owning version row | Corrected in design; two-session PostgreSQL tests required |
| Routing Path primary key could be changed while version is DRAFT | Route content guard rejects changes to `routing_path_id`, even when no dependent records exist | Retained in v0.9 draft; dedicated behavioural test supplied |

The v0.3 through v0.7 corrections remain: assessment lifecycle is independent of Event Map Version status; replacement predecessor is explicit; one direct successor is enforced; metadata is state-specific; evidence reference/capture metadata is immutable; names use whitespace-aware normalisation.

## 5. Routing Path validation — deferred to Navder Studio

The full Routing Path validation mechanism is deliberately deferred until Routing Paths are implemented in Navder Studio.

The agreed future workflow is a **Refresh Validation** action in Studio. It validates the Routing Paths against the current Event Map Version and uses Navder Navigation Core as the sole directed-routing authority.

The future workflow will need to cover the agreed database relational/spatial checks and Navigation Core directed reachability, while respecting existing Path and Path Segment direction, navigation levels and transition structures.

This v0.9 database work does **not** introduce:
- Cryptographic signing.
- Validation attestation or fingerprint storage.
- Attestation invalidation triggers.
- A database-enforced Event Map Version validation approval/publication gate.
- A duplicate routing engine or transition data model.

These are not migration blockers. They remain future Studio implementation work and must not be added to this seven-table migration without a separate decision.

## 6. Existing schema and dependencies

Reuse existing `design.path`, `path_segment`, `path_endpoint`, `zone`, `zone_connector`, `junction`, `terminus`, `map_component_identity`, `asset`, `event_map_version`, and transition structures (`ramp`, `flight`, `escalator` and their path-segment association tables).

Add the Zone Connector composite unique key `(event_map_version_id, zone_id, zone_connector_id)` as the required FK target. `ROUTING_PATH` remains the exact `map_component_identity.component_type` value for the generic identity trigger.

Do not alter `asset_representation.platform`; its current allowed values are `BLENDER` and `UNITY`. Attendee-compatible asset representation/delivery remains a separate asset-pipeline dependency.

The assessor/reviewer/recorder subjects are stable actor identifiers from the separate Studio control-plane identity system; no cross-database FK is proposed. Studio API authorizes `NAVDER_STAFF` / `ADMIN`; customer and attendee DB credentials must not have direct write grants.

## 7. Required behavioural and concurrency tests

The following must become executable tests against `navder_migration_test` after the SQL is approved for test execution:

1. Name uniqueness rejects case variants and leading/trailing ASCII space, horizontal tab, CR and LF (only those four characters are trimmed) in the same Zone + version; allows the same name in another Zone/version; internal whitespace remains significant.
2. Routing Path and map-content associations reject writes when Event Map Version is not `DRAFT`.
3. Wrong `ROUTING_PATH` component identity type is rejected.
4. Criterion definition UPDATE/DELETE is rejected; active-to-retired succeeds; new criterion version can be inserted.
4a. A second active version with the same exact criterion code is rejected; after retiring the existing active version, a successor version can be inserted in the same transaction. Retired historical versions remain queryable and existing results retain their exact criterion-version FK.
4b. Concurrent attempts to activate two versions of the same exact code cannot both commit; the partial unique index is the final integrity authority. Criterion codes differing only by case remain distinct identifiers under this rule.
5. Assessment can be created/completed/reviewed against DRAFT, IN_REVIEW, APPROVED, PUBLISHED and ARCHIVED Event Map Versions, subject to the Routing Path existing in that version.
6. Assessment metadata constraints reject reviewer fields in DRAFT/COMPLETED and missing actor/time metadata in COMPLETED/REVIEWED.
7. Invalid lifecycle transitions are rejected.
8. Review fails when an active criterion has no result; succeeds when every active criterion has a result.
9. `UNVERIFIED` counts as recorded completeness but remains `UNVERIFIED`.
10. `NOT_APPLICABLE` without nonblank notes is rejected.
11. Results cannot be inserted/updated/deleted after assessment leaves DRAFT.
12. Evidence is inserted as PENDING; evidence reference/capture metadata cannot be rewritten; verification can move once to VERIFIED/REJECTED before review; verification after review is rejected.
13. Review is rejected if any associated evidence remains PENDING; review succeeds when all associated evidence is VERIFIED or REJECTED.
14. A zero-active-criteria catalogue rejects review.
15. Criterion INSERT/UPDATE/DELETE racing with review serializes correctly: review sees the committed catalogue state after waiting; no criterion mutation can commit during the review transaction's locked completeness window.
16. Two concurrent reviews of different assessment rows for the same Routing Path/version serialize on the Routing Path row; only one current REVIEWED assessment remains; replacement supersession is atomic.
17. Concurrent replacement INSERT versus review of the predecessor (and versus review of another assessment on the same Routing Path) follows the route-first lock order and completes without deadlock.
18. Application roles cannot directly INSERT/UPDATE/DELETE assessment rows or directly set REVIEWED; only the approved lifecycle functions can perform assessment creation/completion/review. Function ownership is least-privilege and PUBLIC has no EXECUTE.
19. The controlled create/complete/review functions acquire the Routing Path row before assessment tuple locks; review then acquires the criterion catalogue lock and predecessor row in the documented order.
20. Concurrent result insert/update/delete versus assessment completion/review serializes correctly; no child write commits after completion/review.
21. Concurrent evidence verification versus assessment review serializes correctly; no PENDING evidence is stranded by review.
22. No temporary `SURFACE_CONDITION` criterion is created by this migration.
23. New Event Map Version receives no copied assessment/results/evidence.
27. Concurrent review/replacement and catalogue mutation tests complete without deadlock; test under the actual isolation level configured by the Studio API.
## 8. Explicit non-goals

- No live/event-day surface-condition or hazard reporting.
- No weather-based accessibility status.
- No aggregate accessible/not-accessible qualification field.
- No fixed attendee profiles.
- No new routing engine or transition data model.
- No change to `design.traversal_path`.
- No change to `asset_representation.platform`.
- No structured measurement field until separately decided.
- No migration execution or live database changes.

## 8.1 Additional v0.7 mandatory tests

- Attempt to change `accessibility_assessment_id` through UPDATE, including on a DRAFT assessment with no child records; assert rejection.
- Two-session Event Map Version content-write versus DRAFT-to-IN_REVIEW transition tests for `routing_path`, `routing_path_path` and `routing_path_brand_asset`, testing both lock-acquisition orders.
- Confirm the Studio API uses READ COMMITTED for this workflow, or test serialization-failure/retry behaviour at the configured isolation level.

## 8.2 Additional v0.8 mandatory test (retained in v0.9)

- Select a `DRAFT` Routing Path that has no rows in `routing_path_path`, `routing_path_brand_asset` or `routing_path_accessibility_assessment`. Attempt to UPDATE only its `routing_path_id`. The `guard_routing_path_content_editable()` trigger must reject the change with SQLSTATE `23514` (`check_violation`). The test must verify that the original primary key remains unchanged. The supplied `navder_routing_accessibility_dba_tests_v0_9.sql` is a fixture-driven test: pass the selected ID with `psql -v routing_path_id=<id>`. It runs inside a transaction and rolls back.

## 9. v0.9 DBA corrections and deployment checks

### 9.1 SECURITY DEFINER search path

All three controlled lifecycle functions use:

```sql
SET search_path = pg_catalog, pg_temp
```

Their application table references are schema-qualified. The `design` schema is not placed on the function search path. This reduces the risk of object shadowing in SECURITY DEFINER execution.

The function owner and EXECUTE grants are not guessed or hard-coded in the migration. Before execution, the DBA must:
- Assign all three functions to a dedicated least-privilege `NOLOGIN` executor role.
- Ensure that executor has only the minimum required table and sequence privileges.
- Revoke direct assessment-table `INSERT`, `UPDATE` and `DELETE` from application roles.
- Grant function EXECUTE only to the trusted Studio API database role.
- Confirm PUBLIC has no EXECUTE and audit inherited memberships/effective privileges.
- Confirm customer and attendee credentials cannot execute the wrappers or write assessment tables.

The companion `navder_routing_accessibility_dba_verification_v0_9.sql` contains read-only queries for function ownership/ACL/search_path, role membership, effective function privileges, effective assessment-table privileges and the Zone Connector duplicate preflight. It does not alter grants or role memberships.

### 9.2 Zone Connector composite key

The preflight query groups by `(event_map_version_id, zone_id, zone_connector_id)` and reports groups with more than one row. It must return zero rows before the unique constraint is added. The supplied 16 December baseline already has `zone_connector_id` as a primary key, so duplicates are not expected if the target database matches that baseline. The target result must nevertheless be captured.

### 9.3 Routing Path primary-key behavioural test

The v0.8 test is retained as `navder_routing_accessibility_dba_tests_v0_9.sql`. It now selects an unused negative bigint for the attempted key change, ensuring that the test exercises the immutability guard rather than accidentally colliding with another primary key.

### 9.4 Transactional execution

After separate approval, run the migration in a single transaction using:

```bash
psql -X -v ON_ERROR_STOP=1 -1 \\
  -d navder_migration_test \\
  -f navder_routing_accessibility_dba_draft_v0_9.sql
```

This does not authorise execution. It is the proposed execution method once all preconditions and concurrency/security checks are satisfied.

### 9.5 Concurrency test requirements

The following tests remain mandatory and require two independent PostgreSQL sessions. The SQL draft contains the locking implementation and a test protocol, not proof of runtime behaviour.

**Event Map Version content locking — repeat for each of the three tables**
- `design.routing_path`
- `design.routing_path_path`
- `design.routing_path_brand_asset`

For each table, test both lock winners:
1. Content transaction first: perform a valid content INSERT/UPDATE/DELETE, leave the transaction open after the trigger acquires the Event Map Version `FOR SHARE` lock; in the other session attempt the lifecycle status update. Confirm it blocks. Commit content; confirm lifecycle update then proceeds.
2. Lifecycle transaction first: update the Event Map Version status and leave it uncommitted; in the other session attempt the content change. Confirm it blocks. Commit lifecycle; confirm content transaction resumes and fails because the version is no longer DRAFT.
3. Confirm no authored content commits after the lifecycle transition has committed.
4. Repeat using the actual Studio API isolation level. If stronger than READ COMMITTED, prove that serialization failures abort and the whole transaction is retried.

**Assessment lifecycle concurrency**
- Replacement assessment creation versus review of its predecessor.
- Result INSERT/UPDATE/DELETE versus assessment completion.
- Evidence INSERT/verification versus assessment completion.
- Result INSERT/UPDATE/DELETE versus assessment review.
- Evidence INSERT/verification versus assessment review.
- Criterion catalogue INSERT/UPDATE/DELETE versus assessment review.
- Two concurrent attempts to activate competing versions of the same exact criterion code.

For each scenario, capture both sessions' statements, wait/block behaviour, commit/rollback outcome, SQLSTATE on expected failures, and final row state. Confirm the documented lock order and absence of deadlocks. The partial unique index must prevent both competing criterion activations from committing.

**Important:** these are test requirements, not completed test results. Do not mark them passed until run against the target PostgreSQL database.

## 10. Deliverables and current status

- `navder_routing_accessibility_dba_draft_v0_9.sql` — revised seven-table DDL, v0.8 primary-key immutability correction retained, safer SECURITY DEFINER search paths, and validation workflow explicitly deferred.
- `navder_routing_accessibility_dba_spec_v0_9.md` — updated DBA review specification, concurrency matrix, security requirements and Refresh Validation scope.
- `navder_routing_accessibility_dba_tests_v0_9.sql` — fixture-driven Routing Path primary-key immutability test with collision-safe candidate ID.
- `navder_routing_accessibility_dba_verification_v0_9.sql` — read-only target-database ownership, ACL, membership, effective privilege and Zone Connector preflight checks.

**Status:** No database changes have been made. The SQL has not been executed or syntax-tested against PostgreSQL. The v0.9 files incorporate static-review corrections, but v0.9 is still a DBA review draft and is not authorised for execution. Actual two-session concurrency tests, target-database security/grant verification and the Zone Connector preflight result remain outstanding.
