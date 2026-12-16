# Shared architecture decisions

This is the cross-workstream decision index. Detailed table definitions, policies, and implementation notes remain in the linked architecture and phase documents. A decision is listed as approved only when supported by an explicit product decision or an approved phase checkpoint; implementation alone is not approval.

## Approved

- **Tenant boundary:** `organizations` represent contractor businesses using Construction AI. Tenant-owned records use `org_id` and tenant-scoped relationships and authorization. `organizations` are separate from external CRM Accounts. See [review-v3 architecture decisions](../schema-review/review-v3/ARCHITECTURE_DECISIONS.md) and the [Phase 1E checkpoint](../schema-review/review-v3/PHASE1E_CHECKPOINT.md).
- **Unified CRM Accounts:** `accounts` are the central external-party records. `account_roles` supports multiple classifications; contacts can associate with multiple accounts; project, employee, contact, supplier, alias, and approval relationships remain explicit. See [review-v3 architecture decisions](../schema-review/review-v3/ARCHITECTURE_DECISIONS.md) and [CRM reconciliation](../schema-review/review-v3/ARCHITECTURE_RECONCILIATION.md).
- **Proposal and estimate lifecycle:** proposals exist independently of projects and connect to customers and contacts. Estimates are versioned; an award may create a project or associate with an existing one. The original accepted estimate is preserved as the project's initial immutable cost baseline; later awards are tracked separately. QuickBooks remains the accounting system of record; payment processing, payment reconciliation, and accounting writeback are outside the approved database scope. See the [Phase 1E checkpoint](../schema-review/review-v3/PHASE1E_CHECKPOINT.md) and candidate SQL in `docs/schema-review/review-v3/`.
- **Phase 1F Document Management:** the candidate foundation provides centralized documents, immutable versions, typed links, exact-version processing provenance, private Storage controls, retention and audit structures. Preserve its relationships, security policies, and versioning behavior. The checkpoint validates the candidate foundation, not application integration. See [Phase 1F](../schema-review/review-v3/PHASE1F_CHECKPOINT.md).
- **Phase 1G label configuration:** tenant terminology is stored as sparse `organization_entity_labels` overrides for identifiers in a controlled registry. Defaults and customizability live in a centralized application registry. Labels do not rename physical schema/API identifiers; `activity:note` is a label identifier, not a separate Notes entity. See [Phase 1G](../schema-review/review-v3/PHASE1G_CHECKPOINT.md).
- **Blueprint module boundary:** blueprint/window validation remains a separate module with provider interfaces and its own processing flow. Do not merge future CRM or validation modules into `WindowValidationService`. See [architecture notes](../ARCHITECTURE.md).

## Proposed, not yet approved

- The detailed company/customer/supplier-to-organization/account migration crosswalk, role conversion, compatibility adapter, document import scope, and staged CRM cutover in [CRM reconciliation](../schema-review/review-v3/ARCHITECTURE_RECONCILIATION.md) are recommendations, not authorization to migrate data or cut over.
- The sequence and timing for moving candidate migrations into the active Supabase migration chain require a separate release decision and rehearsal.
- Search, mobile capture, automated cleanup, external supplier/accounting connectors, and deeper AI/blueprint document integration remain future work, not committed feature decisions.

## Unresolved product and migration questions

- Who is the designated owner for each migrated organization, and how should legacy `admin`, `reviewer`, and `employee` roles map to the candidate roles?
- How should inactive companies, memberships, and former employees map to suspended/revoked access while preserving history?
- What deterministic crosswalk resolves duplicate customers/suppliers and colliding legacy IDs?
- Are existing local blueprint uploads and generated reports in scope for document import?
- Does any process still rely on the retired `project_contacts.is_primary` field?
- What retention targets and provider prices should drive cost estimates and cleanup policy?

See [remaining issues](../schema-review/review-v3/REMAINING_ISSUES.md) for deferred application and operations work. These questions must be resolved before production conversion or cutover; they do not reopen the approved Phase 1E/1F architecture.
