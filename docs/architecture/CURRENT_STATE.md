# Construction AI current state

**Snapshot:** 2026-12-16, repository `main` at commit `d6d7197` (`Add Phase 1G entity labels and CRM reconciliation`). The Phase 1G commit is tagged `construction-ai-phase1g-validated`; Phase 1E and Phase 1F checkpoint tags remain in its history. At inspection, `main` was four commits ahead of `origin/main`; unrelated untracked local tools, workbooks, review-v1/v2 files, and sample blueprint PDFs were present and left untouched. Recheck Git state before each task.

## Implemented and locally validated

- **Phase 1E candidate database:** review-v3 migrations 001–003 cover the approved tenant, Accounts, CRM, proposal/estimate, award, approval, alias, audit, picklist, and security foundation. Its checkpoint records 73/73 pgTAP assertions and 13/13 local integration checks passing. See [Phase 1E](../schema-review/review-v3/PHASE1E_CHECKPOINT.md).
- **Phase 1F candidate Document Management:** additive migration 004 adds document/version records, typed associations, access restrictions, exact-version processing provenance, retention/audit structures, and private Storage policies. The checkpoint records 126 pgTAP assertions and 14 local HTTP/concurrency checks passing. See [Phase 1F](../schema-review/review-v3/PHASE1F_CHECKPOINT.md).
- **Phase 1G label foundation and reconciliation:** additive candidate migration 005 adds organization-scoped label overrides and controlled identifier validation. `app/entity_labels.py` holds application defaults and the resolver; tests cover the database and resolver. Phase 1G validation records 157 pgTAP assertions, 14 local integration checks, and 13 unit tests passing. The Phase 1G commit is `d6d7197`. See [Phase 1G](../schema-review/review-v3/PHASE1G_CHECKPOINT.md), [validation instructions](../schema-review/review-v3/VALIDATION.md), and [CRM reconciliation](../schema-review/review-v3/ARCHITECTURE_RECONCILIATION.md).
- Validation above used isolated disposable local Supabase environments. It is not production certification or evidence of a hosted deployment.

## Active application and integration status

- **Candidate database is not the active CRM database.** Candidate migrations 001–005 remain in `docs/schema-review/review-v3/`; the original CRM migration chain remains under `supabase/migrations/` and was not changed by these milestones.
- The existing CRM source still uses legacy `companies`, `customers`, and `suppliers` contracts. It is not yet adapted to `organizations`, unified `accounts`, candidate memberships, or candidate RPCs. No production data has been migrated and no cutover has occurred.
- Phase 1G added a standalone label defaults module. No CRM screen or existing CRM service consumes label overrides; no general configuration UI was built.
- Phase 1F document metadata and private Storage are candidate database capabilities. The authenticated application upload/completion service, CRM document screens, and document associations are not integrated.
- **Blueprint/AI processing remains a separate existing module.** The current architecture describes `WindowValidationService`, local storage, PDF preflight, text extraction, Vision analysis, optional OCR for scanned-page text needs, validation, and report generation. It has not been connected to candidate Document Management or candidate CRM records. See [architecture notes](../ARCHITECTURE.md) and the integration mapping in [CRM reconciliation](../schema-review/review-v3/ARCHITECTURE_RECONCILIATION.md).
- Supplier transaction ingestion, invoice extraction, expense reconciliation, estimated-versus-actual reporting, accounting connectors, payment flows, mobile capture, and automated retention cleanup are not implemented by these checkpoints.

## Planned Application Capabilities

The following are planned product capabilities, not currently implemented functionality or approved database structures and detailed workflows:

- Activities and Notes, with Notes represented as an Activity subtype rather than a separate entity.
- Tasks and a shared Calendar.
- Future email and personal calendar integrations.
- **Strategic product capability:** AI-assisted blueprint analysis, material takeoffs, discrepancy identification, and estimate generation. The existing blueprint engine is an initial separate module; these broader capabilities are not implemented or validated as an integrated workflow.

Phase 1G's `activities`, `activity:note`, and `tasks` label identifiers provide terminology configuration only. They do not establish these features or add corresponding application/database entities.

## Remaining integration gaps

- Approve tenant owner, legacy role, inactive membership, account consolidation, document import, legacy project-contact-primary, and retention/pricing decisions listed in [shared decisions](./DECISIONS.md) and [remaining issues](../schema-review/review-v3/REMAINING_ISSUES.md).
- Rehearse a deterministic, sanitized data crosswalk in a disposable environment, then build an incremental CRM service adapter while preserving existing screen behavior.
- Implement and validate authenticated document upload, trusted completion, document linking, version selection, and signed-URL flows before connecting CRM and blueprint processing.
- Plan parity/security testing, write freeze, cutover, and rollback before any hosted migration. QuickBooks remains the accounting system of record; do not add payment processing or accounting writeback without a separate decision.

## Recommended next milestones

1. Resolve the blocking migration and ownership decisions and approve a sanitized-data rehearsal scope.
2. Rehearse candidate schema and CRM data mapping locally; validate counts, relationships, permissions, and old-to-new behavior without touching hosted data.
3. Reconnect the existing CRM incrementally through an adapter and targeted service changes, with regression coverage. Keep the existing UI behavior during this stage.
4. Integrate Phase 1F document flows and then the blueprint engine through its established module boundary; validate version provenance and tenant authorization end to end.
5. Seek separate approval for hosted rollout only after rehearsal, application parity, rollback, and security review are complete.
