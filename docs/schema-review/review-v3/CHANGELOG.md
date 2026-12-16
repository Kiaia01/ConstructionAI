# Phase 1C changelog

- Added `003_secure_operations.sql` for role-checked alias approval/archive, estimate approval, proposal award, tenant-aware relationship triggers, audit writes, membership updates, table CRUD policies, and document Storage authorization.
- Added approved estimate cost recomputation from estimate lines and distinct immutable baseline rows for the initial award and additional awards.
- Kept the single contact association source and preserved CRM account/contact, project employee/contact/vendor, supplier-account and alias structures.
- Added trusted provisioning/invitation responsibility contract and behavioral pgTAP starter tests.
- Added a regression mapping to the existing CRM database test files.

This package was subsequently validated in a disposable local Supabase environment during Phase 1D/1E; validation evidence and remaining coverage limits are recorded below and in `REMAINING_ISSUES.md`.

- Adopted `accounts` as the unified CRM entity. Renamed `business_parties` to `accounts`, the role table to `account_roles`, contact associations to `account_contacts`, and project associations to `project_accounts`. Renamed account foreign keys and the primary-contact helper.
- Added account role seeds for customers, suppliers, subcontractors, general contractors, architects, partners and individual homeowners. Accounts may hold multiple classifications.
- Kept `organizations` as the separate tenant entity.
- Recorded the UI convention that Accounts is the navigation category with Customers, Suppliers and Subcontractors as filtered views. Application files were not changed.

## Local validation fixes

- Seeded picklist definitions in migration 001 before `picklist_field_registry` foreign keys require them; migration 002 remains idempotent.
- Granted authenticated audit-event reads subject to the existing owner/admin RLS policy.
- Corrected the Storage bucket test to use the Supabase `storage.buckets.public` column.
- Added a second test owner so revoked-membership behavior and last-owner protection can both be exercised.
- Updated proposal association tests to verify that direct project linking is privilege-protected and award RPCs reject a project belonging to another customer.
- Applied 001, 002 and 003 in an isolated local Supabase stack. All four review-v3 pgTAP files passed serially, 49 assertions total. The stack was stopped after testing.

## Phase 1E security and regression validation

- Serialized last-active-owner removals by locking the tenant row in `private.prevent_last_owner`, preventing concurrent revocations from both observing the other owner as active.
- Corrected new-project award cost assignment to use the approved estimate's computed line total before inserting the project.
- Prevented deactivation of in-use tenant picklist overrides, matching the existing custom picklist value protection.
- Restricted Storage object deletion to linked, authorized tenant documents. Tested Storage upload, move, delete, and signed URL paths through the local Storage API because Supabase blocks direct SQL deletion from `storage.objects`.
- Expanded project/account/contact/employee and picklist CRM regressions, awarded work on an existing project, baseline immutability, and duplicate award rejection.
- Added a local integration harness for concurrent awards, concurrent owner removals, and Storage API authorization.
- Clean local run: all 5 pgTAP files passed serially (73 assertions); all 13 local integration checks passed. No hosted project or application code was touched.

## Phase 1F centralized document management

- Added `004_document_management_foundation.sql` as an additive continuation of the validated candidate schema. It introduces immutable file versions, current-version compatibility pointers, typed shared associations, access restrictions, exact-version processing/extraction provenance, retention holds, external source references, and organization-attributed usage events.
- Enforced shared-by-default tenant reads, layered category/document restrictions, role-gated changes, assigned-record upload intents, trusted upload completion, immutable Storage keys, and original-source retention.
- Added explicit purge eligibility checks for business/audit/provenance holds and expired temporary processing artifacts. Cleanup scheduling and application flows remain deferred.
- Updated the Phase 1C/1E document fixtures for version-keyed Storage objects and retained compatibility for the Phase 1E path predicate signature.
- Added `phase1f_document_management_test.sql` and upgraded the local HTTP harness to exercise verified completion and original-file delete denial.
- Validation runs against an isolated local stack only: all six pgTAP files passed (126 assertions), and all 14 local integration checks passed. Details are recorded in `PHASE1F_CHECKPOINT.md`.

## Phase 1G record-label foundation and reconciliation

- Added candidate-only migration `005_organization_entity_labels.sql`; it follows 001–004 and does not alter the active Supabase migration chain.
- Added a protected global identifier/customizability allowlist and tenant-owned overrides with owner/admin-only writes, forced RLS, fixed-key and label validation, and trusted audit capture. Only overrides are stored per organization.
- Added `app/entity_labels.py` as the centralized defaults registry, including `activity:note`; no CRM screens or existing services consume it yet. No Activity, Task or Notes tables were added.
- Added behavioral pgTAP and Python unit coverage and documented active CRM-to-candidate mappings, role/owner decisions, rehearsal order and rollback strategy in `ARCHITECTURE_RECONCILIATION.md`.
- Clean isolated local run applied 001–005; all seven pgTAP files passed (**157 assertions**), all 14 existing Storage/concurrency integration checks passed, and all 13 label-registry unit tests passed. The scratch stack was stopped. No hosted project or active CRM migration was touched.
