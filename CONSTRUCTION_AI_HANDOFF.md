# Construction AI — Project Handoff
**Date:** December 10, 2026 | **Status:** Proposed requirements and architecture; implementation verification pending

## 1. Purpose and operating instructions
Construction AI is a proposed multi-tenant B2B SaaS platform for small and midsize contractors. Its purpose is to connect construction project operations, procurement, expense reconciliation, estimating, labor, customer billing and job profitability. Start with one authorized contractor and demonstrate value before expanding commercially. QuickBooks is intended to remain the accounting system of record.

Codex: inspect the existing repository, README, PROJECT_ROADMAP.md, app, tests, docs, config, archive and Transaction POC folder before making changes. Compare actual implementation against this document. Classify each requirement as implemented, partial, new, or deferred. Preserve working functionality and existing identifiers. Do not treat proposed architecture as implemented. Present a gap analysis, dependency-ordered plan, effort and costs for approval before code changes, migrations, paid services or production connections. Do not overwrite existing roadmap or documentation without reconciliation. Never commit credentials, real customer documents or sensitive transaction exports to Git. Use synthetic or authorized test data.

## 2. Existing project context
- Local project folder: `Construction-AI-POC`; previously pushed to GitHub repository `Kiaia01/ConstructionAI` (current repository state not verified).
- Earlier dated Codex workspace contains `blueprint_mvp` with Python extraction scripts, web app and projects.json. Verify what was migrated; do not delete it.
- Existing project screenshot shows app, docs, tests, reports, uploads, temp, archive, scripts, config, README.md, requirements.txt, PROJECT_ROADMAP.md and Modelfile.
- Transaction POC contains Ring's End transaction summary spreadsheets, including `account-activity-147488-2026-11-10-to-2026-12-09.xlsx` and `AI Rings Portal Transaction Summary.xlsx`. Inspect locally only with authorization; contents not verified in this handoff.
- Earlier blueprint work included PDF preflight, page splitting, embedded text extraction with timeout, rendering, vision extraction, window/opening schedules and consideration of DXF parsing with ezdxf/netDxf. Preserve plan-to-order/delivery/installation tracking concepts where present. Verify existing model and storage technology; SQLite was discussed but not confirmed here.
- Prior browser-agent trial retrieving individual supplier order descriptions encountered timeouts; exact cause unknown. Prioritize deterministic extraction, resumability and instrumentation.

## 3. Product scope and users
Contractor owner/admin, project manager, employee/field worker, bookkeeper and optional consultant/support administrator. Each company owns its customers, projects, supplier accounts, documents and transactions. Roles restrict access; cross-company access denied by default. Mobile capture should be simple enough for field workers with little technical experience. Branded responsive web/PWA, not a ChatGPT-facing interface. Avoid building a full CRM, accounting suite or payroll system initially.

## 4. Functional requirements and prioritized backlog
| ID | Priority | Requirement | Acceptance / outcome |
|---|---|---|---|
| F01 | P0 | Repository and schema gap analysis | Inventory actual functionality, reuse and migration risks; approved plan before changes |
| F02 | P0 | Development database and tenant foundation | Project-scoped Supabase development connection; versioned migrations; isolation tests |
| F03 | P1 | Company, customer, project and supplier maintenance | CRUD, search, active/inactive status, external IDs, CSV import; project belongs to correct customer/company |
| F04 | P1 | Project aliases | Preserve original supplier job reference; normalize spelling; approved alias mappings; ambiguous references go to review |
| F05 | P1 | Supplier spreadsheet import | Import Ring's End summary; preserve original rows and IDs; idempotent repeat imports; show totals by project |
| F06 | P1 | Mobile photo/PDF capture | Camera/upload, private original document storage, extraction preview, retake on poor quality |
| F07 | P1 | AI invoice extraction and validation | Supplier, invoice/order number, date, description, line items, quantity, unit price, subtotal, tax, total; validate arithmetic; unknown fields not fabricated |
| F08 | P1 | Dynamic clarification and assignment | Prompt only for missing/ambiguous required information; active project selection; general expense or review later; confirmation before posting |
| F09 | P1 | Basic duplicate detection | Multiple source records can support one canonical expense; no automatic merge on amount/date alone; review ambiguous cases |
| F10 | P1 | Estimate and customer invoice import | Capture existing PDF/Excel/Word or image estimates and outgoing invoices; distinguish cost estimate from selling price; preserve revisions |
| F11 | P1 | Dashboard and exceptions | Project totals, unassigned expenses, duplicates, missing fields, estimated vs actual costs, invoiced amounts; clearly label incomplete data |
| F12 | P2 | Email forwarding ingestion | Dedicated customer-specific inbound address; attachment extraction, sender validation, duplicate prevention and provenance |
| F13 | P2 | Gmail/Outlook integration | Customer-authorized OAuth, least privilege, secure token refresh, filters, incremental retrieval and reauth alerts |
| F14 | P2 | Ring's End browser connector | Authorized read-only portal retrieval of summary and individual order/invoice descriptions; incremental sync, checkpoints, retries, progress and auth alerts |
| F15 | P2 | Advanced cross-source reconciliation | Link portal, email, photo, spreadsheet and accounting records; approved matches, reversals, audit history |
| F16 | P2 | Labor tracking | Hours, employee/subcontractor, project, work date, internal loaded cost and customer billing rate separately; mobile entry later |
| F17 | P2 | Budgets, change orders and payments | Approved cost baseline, estimate versions, scope changes, deposits/progress invoices, outstanding balances |
| F18 | P2 | Branded alerts | Email notifications for missing info, failed imports, duplicates and exceptions; no sensitive data in notification by default |
| F19 | P3 | QuickBooks read-only integration | Validate Online vs Desktop and supported entities; customer/project mappings; compare invoices, expenses and payments |
| F20 | P3 | Complex accounting reconciliation | Partial/consolidated payments, credits/returns, split allocations, missing documents, many-to-many matches; human approval |
| F21 | P3 | Approved accounting writeback | Only after API capability and accounting controls validated; idempotent writes, audit and failure recovery |
| F22 | P3 | Branded estimate/invoice generation | Optional if contractor needs it; avoid duplicating QuickBooks; approvals and change orders |
| F23 | P4 | Additional suppliers and commercial scaling | Reusable connectors, onboarding, tenant administration, push/voice, consultant monitoring, usage/cost/profitability |

Priorities are proposed, not commitments. P0 is prerequisite; P1 is initial demo; P2 adds automation and financial depth; P3 accounting integration; P4 expansion. Implement thin vertical slices rather than all tables and features at once. Basic profitability requires complete cost and revenue data; otherwise label as provisional.

## 5. Proposed data model
Use relational PostgreSQL with tenant/company ID on tenant-owned records, foreign keys and tenant-consistent constraints. Review existing models first. Use decimal monetary amounts and explicit currency, dates and timestamps. Retain original identifiers and provenance. Separate raw source records from canonical business records.

| Entity | Key relationships / fields |
|---|---|
| companies | Tenant ID, name, status, contact |
| users / memberships | Auth user, company, role, status; many-to-many membership |
| customers / contacts | Company, name, address, contact, external IDs |
| projects | Company, customer, project name, site, description, status, dates, external IDs |
| project_aliases | Company, project, optional supplier, original/normalized alias, approval |
| suppliers / supplier_accounts | Company, supplier identity, account reference, connector type; secret reference only |
| source_documents | Company, source type, private storage key, hash, received date, extraction status, provenance |
| source_transactions | Company, source, external record ID, raw job reference, original values, document link, import run |
| expenses / supplier_invoices | Company, supplier, invoice/order identifiers, dates, description, amounts, currency, status, external accounting ID |
| expense_line_items | Expense, description, quantity, unit, unit cost, tax, total |
| expense_allocations | Expense or line item, project, amount/percentage, approval; sum validated |
| project_estimates / estimate_lines | Project, version, status, estimated costs, selling prices, scope, labor, materials, markup, contingency |
| project_budgets / change_orders | Project, approved baseline, revision, scope, cost and price changes |
| labor_entries / labor_rates | Project, worker, date, hours, internal loaded rate, billable rate, approval; historical rate snapshot |
| customer_invoices / invoice_lines | Project/customer, invoice number, date, due date, charges, tax, status, external ID |
| payments / payment_allocations | Direction, payer/payee, date, amount, reference, allocations to invoices/expenses |
| reconciliation_matches / exceptions | Source and canonical links, evidence, confidence, status, reviewer, timestamps; support many-to-many |
| integration_connections | Company, provider, scope, status, secret/token reference, last sync |
| processing_jobs / costs | Company, source, job status, checkpoint, attempts, counts, duration, provider, model, units, estimated/actual cost |
| audit_events / notifications | Actor, action, entity, timestamp, change metadata, delivery status |
| construction documents / plan entities | Reuse existing plan, page, opening, schedule, order, delivery, installation and exception models where verified |

For P1, use only entities required for customer/project/supplier maintenance, raw source capture, canonical expenses, line items, basic allocation, estimates and outgoing invoices. Defer complex payment and billing tables until needed. Never conflate a supplier invoice, customer invoice, payment and expense. Source records may link to multiple canonical records and vice versa when needed.

## 6. Processing and reconciliation design
Capture → classify → extract → validate → match → clarify/review → approve → report → optional accounting sync. Preserve original documents and extracted fields, including confidence and corrections. Deterministic checks first (exact external IDs, document hash, supplier invoice number, arithmetic, approved aliases). Use fuzzy/AI matching only for ambiguity, with evidence and review thresholds. Identical dates/amounts are insufficient for merging. Support credit signs, returns, partial shipments, partial payments and split projects. Unmatched source records become provisional expenses only after appropriate validation. Avoid double-counting source documents or payments as expenses. Reprocessing must be idempotent; corrections reversible and audited.

Example: a Ring's End portal record, emailed PDF and mobile photo may all refer to one $1,248.50 expense. Retain three sources, one canonical expense, and the evidence linking them. This is illustrative, not actual contractor data.

## 7. Project financial reporting
Track original estimate, approved revisions/change orders, estimated internal cost, actual materials/labor/subcontractor/other costs, customer contract price, invoiced amount, payments and outstanding balance. Distinguish labor cost from billable labor (e.g. 40 hours × $35 internal cost vs × $85 billing rate; loaded cost may include taxes/benefits). Do not double-count payroll or supplier payments. Gross profit = recognized project revenue minus applicable project costs; invoiced revenue minus recorded costs is only a provisional billed-margin measure unless recognition and completeness are established. Show cost variance, projected margin, outstanding receivables and missing data. No formal accounting or tax conclusions without validation.

## 8. Architecture and technology decisions
- Existing Python application: inspect and retain where practical. Do not rewrite solely to adopt a new stack.
- Supabase/PostgreSQL: preferred candidate for relational cloud database, Auth, private Storage, RLS, APIs and optional Realtime/Cron/Queues/Edge Functions. Evaluate migration from actual current storage. Free development project `Construction-AI-Dev`; separate production later. Pricing and limits require current verification.
- Supabase MCP: official project-scoped connection to Codex, initially read-only, OAuth if supported. Use generated official setup instructions. No production or destructive access; migrations in Git, reviewed and tested before applying. Native Supabase AI assistant optional for routine SQL; do not allow schema drift from repository.
- Frontend: responsive branded PWA; evaluate existing UI before selecting React/Next.js or another framework. Camera capture and dynamic clarification should be interactive, not dependent on a long background workflow.
- AI: OpenAI API or suitable provider for document extraction and ambiguity resolution. Structured outputs, validation, confidence, human review, model/cost evaluation. Subscription and runtime API billing separate. Use deterministic code where possible.
- Playwright: reusable supplier-specific deterministic browser connectors; no per-execution software fee expected, hosting costs separate. Retrieval preference API → authorized email/export → PDF → browser automation → AI-assisted browser → manual. Respect terms, MFA/CAPTCHA and access restrictions; do not bypass. Inspect permitted endpoints only with authorization. No credentials in code, logs or prompts.
- n8n: optional orchestration, not a prerequisite. Evaluate Supabase scheduling/queues or existing worker first. If used, asynchronous authenticated REST job submission returns job ID; worker persists progress/checkpoints; authenticated completion webhook triggers reconciliation. Self-hosted Execute Command is an alternative, not cloud default. Verify commercial license before hosting or embedding for customers.
- Cloud deployment: customer computer should not need to remain on for cloud-hosted workflows; local development on Mac. QuickBooks Desktop or supplier restrictions may require an authorized local connector/manual fallback. Evaluate Vercel, Railway or other compatible hosting after architecture review.
- Email: forwarding quick win before full OAuth. Direct mailbox integration requires consent, secure token storage/refresh, scope review and possible provider verification. No passwords in database.
- QuickBooks: read-only first, confirm API support and accounting semantics, approved writes only. Customer owns accounts/credentials.

## 9. Security, reliability and testing
Tenant isolation across database, storage, API and workers; RLS plus server-side authorization and tenant-consistent foreign keys. Service-role secrets server-only. Private document buckets and expiring authorized URLs. Least privilege, secret manager, redacted logs, retention/deletion policy, backups and restore tests (database and files separately). Separate dev/prod; synthetic data in dev where possible. Audit approvals, source provenance and changes. Test cross-tenant denial, duplicate imports, ambiguous references, missing fields, credits, split allocations, retry/restart, auth expiry, extraction accuracy, totals and regression of blueprint functionality. Provide job progress (processed/total where known, status, elapsed time, errors), cancellation/resume where feasible; never claim exact percent if total unknown.

## 10. Cost register and commercialization
Maintain vendor, service, purpose, environment, pricing unit, free allowance, fixed monthly cost, variable cost, estimated usage, actual spend, customer attribution, assumptions, date verified, licensing and owner. Separate development (ChatGPT/Codex credits), shared infrastructure (database, hosting, storage, orchestration), per-customer processing (AI tokens/images, browser compute, email/SMS), and support labor. Track cost per document/job/customer; set budget alerts and approval before paid upgrades. Earlier cost figures were illustrative, not quotes: Supabase free then possible ~$25/month base; Playwright local free; n8n optional; cloud worker/hosting and AI variable. Verify all current prices and limits before commitments. Start with customer-owned connections and separate tenant data; evaluate reusable connector templates and licensing before commercialization. Potential setup/subscription/support pricing discussed but unvalidated; do not treat as approved. Measure time saved, reconciliation accuracy, missing expense recovery and project visibility with pilot contractor.

## 11. Development sequence and gates
1. Read-only inventory of repository, roadmap, schema and transaction samples. Confirm Git status and baseline tests; identify reusable functionality.
2. Propose minimum schema and migration plan, tenant isolation and Supabase setup; get approval. Connect dev MCP read-only first.
3. Implement foundation and customer/project/supplier maintenance, alias mapping and spreadsheet import. Demo project totals and repeat-import safety.
4. Add photo/PDF capture, extraction, dynamic missing-field prompts, original document retention and basic cross-source matching. Demo one expense from multiple sources.
5. Import estimates and outgoing invoices; display provisional project financial dashboard. Add line-item detail where useful.
6. Add email forwarding, then OAuth and Ring's End connector in prioritized order based on pilot value. Instrument progress, checkpoints, costs and failures.
7. Add labor, change orders, budgets, payments and advanced matching; QuickBooks read-only then approved writeback if justified.
8. Expand suppliers, branded alerts, commercial onboarding and multi-tenant operations after pilot validation.

## 12. Persistent project documentation
Reconcile existing files before creating new ones. Suggested maintained documents: AGENTS.md (working rules), PROJECT_ROADMAP.md (priorities), BUSINESS_REQUIREMENTS.md, ARCHITECTURE.md, DATABASE_SCHEMA.md, COST_REGISTER.md, DECISION_LOG.md, DEVELOPMENT_STATUS.md. Avoid duplicate sources of truth; cross-link and update as decisions change. Record assumptions, approvals, test results, blockers and next steps. Keep documentation concise and version-controlled. Do not commit this handoff if it contains sensitive data; review first.

## 13. Open decisions and immediate Codex deliverable
Actual schema and code status; migration need; existing frontend and worker compatibility; Supabase project availability; supplier terms and authentication; actual invoice formats and data quality; QuickBooks edition/API; cost and revenue completeness; tenant roles; email forwarding provider; hosting and commercial licensing. No connection, migration, code edit or deployment has been performed by this handoff.

First deliverable: a concise current-state assessment, requirement gap matrix, proposed minimum schema, prioritized implementation plan with estimates/dependencies, cost register baseline and explicit approval requests. Do not implement until Keith approves. Ask focused questions only where repository inspection cannot resolve a material decision.
