# Phase 1G architecture reconciliation

**Scope:** Reconcile the active CRM application with the approved Phase 1E/1F candidate. The active CRM and migration chain remain unchanged. The candidate order is 001–005 in `docs/schema-review/review-v3/`.

## Requirement coverage

| Requirement | Candidate database | Current application | Assessment |
| --- | --- | --- | --- |
| Central document registry and private Storage | `documents`, `document_versions`, private `private-documents` bucket, immutable version keys (`004_document_management_foundation.sql`) | `LocalStorageService` writes to local `uploads/` | Database implemented and validated; app not connected |
| Organization ownership and document authorization | Composite tenant FKs, forced RLS, document/category restrictions and Storage path predicates in 004 | Local blueprint uses a configured default company; no Supabase document authorization | Implemented in candidate; integration missing |
| Shared document associations | `document_links` supports accounts, contacts, projects, proposals, estimates, imports, source transactions and supplier expenses; each row has one typed target and version | Blueprint document is project-bound; CRM has no document associations | Candidate supports the listed targets; app integration missing |
| Avoid duplicate physical files | Multiple link rows can reference one document/version; SHA-256 is indexed | Each local upload is copied to a newly generated document directory | Association reuse supported; content deduplication is not enforced |
| Immutable originals and version history | `document_versions`, immutable storage keys, retained source versions and purge guards | Local storage writes `original.pdf`; no version lifecycle | Candidate implemented; local application remains single-file |
| Extraction provenance | `document_processing_runs` and `document_extractions` reference exact version/run and retain evidence/review state | Blueprint run IDs and JSON reports are local; no database provenance | Database implemented; blueprint integration missing |
| Upload/import/generated sources | Version `source_kind` and artifact classifications; external source/reference tables | Current browser flow accepts a PDF upload; reports are generated locally | Schema supports all; application implements local upload only |
| Processing lifecycle | Candidate records status, retry parent, errors, idempotency and review | `WindowValidationService` runs synchronously in-process; failures return to the browser | Schema foundation implemented; queue, resumability and UI are missing |
| Search | Filename, title, type, hash and timestamps provide metadata | Local lists/reports only | Full-text and semantic search deferred; hash index is not a deduplication constraint |
| Usage and cost attribution | `document_usage_events` records bytes and provider units/cost by run/version/org | `ResourceTrackingService` estimates local page/storage/resource usage; provider pricing is not recorded | Candidate foundation implemented; live usage attribution not integrated |
| Mobile capture and secure completion | Upload intent, server completion RPC, private Storage policies | Local multipart PDF form; no camera capture or centralized upload | Missing application workflow; secure server completion contract is documented |
| Retention, purge and audit | Holds, tombstones, eligibility checks, protected originals and audited operations | No local delete/retention workflow | Candidate implemented and tested; scheduled cleanup/UI deferred |
| Organization record labels | Phase 1G `organization_entity_labels` plus stable registry | Phase 1G adds a standalone defaults module; no screens consume it | Foundation only; no CRM UI changes |

## Active CRM to candidate mapping

| Active CRM records (`supabase/migrations/`) | Approved candidate records | Transition notes |
| --- | --- | --- |
| `companies` | `organizations` | Preserve UUIDs where possible; map active/inactive status to active/suspended only after policy approval. |
| `company_memberships` | `organization_memberships` | Preserve Auth user IDs and employee links. Map active/inactive to active/suspended or revoked deliberately. Assign an owner; do not infer one from a generic admin record. |
| `employees` | `employees` | Map company/tenant key and preserve employee UUIDs, status and display-name fields. Reconcile employee-linked memberships first. |
| `customers` and `suppliers` | `accounts` plus `account_roles` | Map customer, supplier, subcontractor/both classifications to multiple role rows. Use a crosswalk if customer and supplier UUIDs collide. |
| `contacts.customer_id` / `contacts.vendor_id` and primary IDs | `contacts` plus `account_contacts` | Create one junction row per association; migrate customer/vendor primary contacts as `is_primary`. Check that every old primary points to a migrated association before setting it. |
| `supplier_accounts` | `supplier_accounts` | Map the supplier FK through the supplier-to-account crosswalk; preserve external references, labels and status. |
| `projects.customer_id`, `owner_employee_id` | `projects.customer_account_id`, `manager_employee_id`; `project_employees` | Preserve the existing primary employee and also retain assignment history/roles where available. Translate `active`, `in_progress`, `abandoned`, and null statuses to the candidate's controlled `project_status` codes. |
| `project_suppliers` | `project_accounts` | Map each supplier association with `relationship_code='supplier'`; preserve multiple-project links. |
| `project_contacts` | `project_contacts` | Preserve links and role codes. The approved candidate intentionally has no separate project-contact `is_primary`; the primary employee remains on the project. |
| `project_aliases` | `project_aliases` | Preserve supplier-account/project links, normalized alias, status, approver and approval time. Memberships must be migrated before approval actors. |
| No active CRM equivalent | `proposals`, `estimates`, `documents`, `document_versions`, processing/usage and transaction structures | Populate only from authorized source data. Existing local blueprint files/reports are not automatically imported by the CRM migration. |

The source migrations create the old schema incrementally: CRM foundation, supplier/project links, contacts/statuses, and people/primary-contact rules. The current `CRMService` and `crm.py` address the old `/companies`, `/customers`, `/suppliers`, `/project_suppliers`, and `associate_crm_contacts` contracts. The candidate does not preserve those physical names or the old bulk-contact RPC. A service/API adapter and equivalent authorized association operations are required before cutover; no UI rewrite is necessary.

## Recommended migration and cutover sequence

1. **Keep both schemas available during rehearsal.** Build a disposable candidate database from migrations 001–005. Export a sanitized snapshot of the active CRM only after separate authorization; never rehearse against the hosted project.
2. **Create a deterministic crosswalk.** Map company→organization, customers/suppliers→accounts, and all contact/project/employee/supplier-account references. Detect ID collisions, orphaned references, duplicate business accounts, invalid primary contacts and alias-approval actors before loading.
3. **Load tenant identity and membership first.** Resolve each Auth user and employee association, role, status and designated owner before loading approvals or tenant-owned records.
4. **Load accounts and contacts, then projects and their assignments/relationships.** Check row counts, FK integrity, primary-contact uniqueness, project manager assignment, supplier links and alias history.
5. **Load proposal/estimate/document data separately.** Use Phase 1F document upload-intent/completion operations for bytes; do not assume database metadata migration copies local PDFs. Preserve source checksums and exact-version provenance.
6. **Build an incremental CRM service adapter.** Translate old resource names and form fields to Accounts and junction tables; replace old RPCs with explicitly authorized candidate operations. Keep screen behavior stable while verifying each route and role.
7. **Run parity and security tests, then plan a controlled cutover.** Freeze old writes for the final snapshot, validate counts and primary relationships, rotate the app connection only after sign-off, and retain a read-only old snapshot.

Rollback is straightforward before any writes are accepted by the new application: point the app back to the old database and discard the candidate. After target-side writes, rollback requires a write freeze and an explicit reverse-sync or restore plan; do not assume the two schemas are bidirectionally compatible. Original files copied to private Storage also require an independently verified restore path.

## Complexity and cost

- **Label foundation:** low complexity; additive migration, fixed registry and small configuration module.
- **CRM data mapping and adapter:** medium/high complexity because of account consolidation, contacts, role differences and replacement RPC semantics.
- **Central document integration:** medium/high complexity; upload verification/completion, storage migration, version selection, signed URLs and tenant authorization all need end-to-end coverage.
- **Storage cost drivers:** retained source and generated versions, backups, downloads/egress, and document size. Phase 1F usage events record byte deltas; there is no deduplication or actual storage billing integration.
- **AI/OCR cost drivers:** pages rendered/sent, provider/model, retries and input/output units. The current blueprint service records local estimated resource use, not actual provider invoices. Phase 1F provides event fields, but integration is still needed. No current vendor price estimate is asserted.

## Decisions and risks

1. **Owner and role mapping:** designate the initial organization owner. Existing `admin`, `reviewer` and `employee` do not map one-to-one to `owner`, `admin`, `manager`, `bookkeeper`, `employee` and `viewer`. Mapping reviewer→manager preserves CRM write ability but grants proposal/estimate approval powers; mapping reviewer to employee/viewer reduces existing write rights. Product approval is required before data conversion.
2. **Inactive records:** approve whether inactive legacy companies/memberships become suspended or revoked and whether historical employees retain data access.
3. **Account consolidation:** approve the crosswalk/duplicate-resolution rule if the same contractor is present as both customer and supplier or UUIDs conflict.
4. **Document import scope:** decide whether existing local uploads/reports are in-scope and whether originals may be copied to tenant Storage. No local or hosted files were imported in Phase 1G.
5. **Legacy project-contact primary:** the final active CRM migration removed `project_contacts.is_primary`; the candidate follows that approved model and keeps one primary project employee. Confirm no unrecorded process depends on the former project-contact primary flag.
6. **Pricing:** actual Storage/AI provider rates and retention targets are needed before forecasting costs.

These are migration and product decisions, not reasons to redesign Phase 1E/1F. The hosted project and active application remain untouched.
