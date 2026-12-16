# Phase 1F document management checkpoint

**Status:** Local candidate implementation and validation complete. This checkpoint is on the existing `main` branch and does not apply the candidate migration to the active application migration chain.

## Implemented

- Additive migration `004_document_management_foundation.sql` extends the Phase 1E candidate with document titles and lifecycle, immutable version rows, current-version compatibility pointers, typed record associations, category/document access restrictions, processing runs and exact-version extraction provenance.
- Active same-organization members share unrestricted linked documents by default. Organization boundaries apply to metadata, links, processing records, external references, Storage objects, and usage. Document and category restrictions intersect. Owners, admins, and managers control restrictions and holds; owners/admins authorize permanent purge and release of retained analysis provenance.
- Upload intent and trusted completion operations bind immutable Storage keys to organization, version, expected size, MIME type, checksum and actor. Storage update/move is unavailable. Original source versions cannot be purged.
- Retention eligibility blocks active holds, retained analysis provenance, issued/accepted proposal snapshots, approved estimate/accounting relationships, source transactions, imports and approved expenses. Temporary generated artifacts have immutable artifact classification and expiry; cleanup is eligible after expiry only if the version is not current and has no hold. Extraction rows, evidence, review decisions, audit events and version tombstones remain after eligible file removal.
- Organization usage events capture storage deltas, processing activity and provider usage/cost fields. External source provenance supports tenant-scoped source connections, multiple provider references, immutable local-copy distinction, checksums, import times and idempotency keys. No external connectors were added.

## Validation evidence

- The isolated scratch Supabase database applied migrations 001–004 in order. The `no files matched pattern: supabase/seed.sql` notice came from the optional generated seed path and did not affect migration or test execution.
- Six serial pgTAP files passed: **126 assertions, 0 failures**. This includes the existing Phase 1C/1E CRM and workflow regression suites plus Phase 1F security, access, retention, provenance, usage, external-reference, retry consistency, and processing-result isolation checks.
- The local HTTP/concurrency harness passed **14 checks**, covering Storage upload, trusted completion, signed URLs, original-source delete denial, cross-organization denial, concurrent awards and concurrent owner removal.
- Total executed checks: **140 passed, 0 failed**.
- Validation used only a disposable local Supabase Docker stack. No hosted Supabase project was linked or modified.

## Compatibility and limits

- Phase 1C/1E proposal and Storage fixtures now include version rows and version-keyed paths. A compatibility overload retains the older two-argument Storage path predicate.
- Historical `documents.storage_*` columns remain as current-version compatibility pointers. The new migration is kept in `docs/schema-review/review-v3/`; moving it into active `supabase/migrations/` requires a separate release decision and dataset rehearsal.
- Previously issued signed URLs remain usable until expiry. The application upload service must verify content and actor before calling the service-role completion function.
- Upload UI, retention prompts, scheduled cleanup, CRM screens, blueprint processing integration and external providers remain outside this checkpoint.

## Checkpoint identity

The local commit and tag identify this schema and test state. The tag is `construction-ai-document-management-phase1f`.
