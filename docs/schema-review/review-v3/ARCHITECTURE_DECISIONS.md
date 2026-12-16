# Architecture decisions

- `organizations` represents a contractor tenant using Construction AI.
- `accounts` is the central external CRM entity for customers, suppliers, subcontractors, general contractors, architects, partners, individual homeowners and other business relationships.
- `account_roles` stores classifications as multiple rows per account. Seeded codes are stable, tenant additions are validated through the `account_role` picklist. No single account-type column is used.
- Contacts can belong to multiple accounts through `account_contacts`; one validated primary contact is allowed per account.
- Projects preserve employee and contact links, supplier/account relationships, aliases, approvals and tenant-scoped ownership.
- Application navigation should use **Accounts** as the main category, with Customers, Suppliers and Subcontractors as filtered views. The current application remains unchanged until the database passes isolated testing, then should be reconnected incrementally.
- Proposals, estimates, awards, source transactions, expenses, and blueprint extraction records remain as described in the Phase 1C schema. Organizations stay separate from Accounts.
- Document access defaults to active members of the same organization. Managers and above may restrict a document or category; both restrictions must grant access when both apply. Project assignment is not required for ordinary reads.
- Source bytes are immutable and original upload/import versions are retained. Non-original cleanup requires explicit eligibility and no business, audit, legal, or retained-analysis hold. Temporary generated artifacts carry an expiry timestamp and become cleanup-eligible after expiry; the cleanup worker is deferred.
- Document links record shared CRM and business associations. Processing runs, extractions, signed proposal snapshots, external provenance and usage are tied to exact document versions where applicable.
- Organization-specific terminology is stored only as overrides in `organization_entity_labels`. Defaults live in the centralized `app.entity_labels` registry; a global database allowlist enforces stable identifiers and customizability.
- `activity:note` is a display-label identifier for a future Activity subtype, not a separate Note table. Labels do not rename database objects, APIs or relationships. Activity, Task, Calendar and Email entities remain unimplemented.
- Adding a future entity type requires an allowlist row and an application default entry, not new label columns or tables. Organization users cannot add types or modify the global allowlist.
