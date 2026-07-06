# Project Roadmap

## Product Vision

Construction AI POC will become an AI-assisted plan review platform for construction companies.

The long-term product should behave like an AI Project Engineer: it should understand architectural drawing sets, validate construction documents, identify inconsistencies, and help project managers make decisions faster.

## MVP Scope

The MVP solves one problem:

**Window Schedule Validation**

The application should answer:

- Are all window references on the plans represented in the Window Schedule?
- Are all Window Schedule entries represented somewhere on the plans?
- Are there quantity mismatches?
- Are there possible window type mismatches?
- Which findings are low confidence and require human review?

No additional construction modules should be built until this workflow is accurate and useful.

## Current Architecture

The app is organized as a modular Python codebase:

- `app/models/`: company, project, document, page, window, and report models
- `app/services/`: PDF processing, page preflight, window extraction, validation, storage, and reporting
- `app/routes/`: CLI entry points now; future API routes later
- `config/`: local configuration defaults
- `uploads/`: local PDF uploads
- `reports/`: generated validation reports
- `temp/`: temporary rendered pages and intermediate files

The architecture is multi-tenant-ready. Core objects carry:

- `company_id`
- `project_id`
- `document_id`

The MVP uses a default company and local file storage.

## Technical Decisions

1. Python only for the MVP.
2. Keep business logic separate from presentation and storage.
3. Prefer embedded PDF text whenever available.
4. Do not treat OCR as the core product strategy.
5. Use rendered images only for visual understanding.
6. Use OpenAI Vision as the primary reasoning path for floor plans, elevations, symbols, and visual relationships.
7. Use OCR only as an optional fallback when embedded text is unavailable and searchable text or metadata is still needed.
7. Keep original PDFs permanently.
8. Do not permanently store rendered page images unless configured.
9. Generate structured validation reports before investing in complex UI or database design.
10. Keep future modules pluggable, but do not build them yet.
11. Track provider usage and estimated resource consumption for each major workflow.
12. Evaluate new features with an Operational Impact Assessment before implementation.

## PDF Processing Strategy

For each uploaded drawing set:

1. Store the original PDF.
2. Split the PDF into page-level records.
3. Detect whether each page has embedded text.
4. Use embedded text for drawing index, notes, sheet titles, and schedules when possible.
5. Render page images only when visual understanding is required.
6. Use OpenAI Vision for image-based schedules, floor plans, elevations, symbols, and relationships.
7. Use a pluggable OCR provider only as optional fallback for scanned pages.
8. Delete temporary rendered images unless configured otherwise.

OCR provider abstraction:

- Azure Document Intelligence
- Amazon Textract
- Google Document AI
- Mistral OCR

## Future Modules

Future modules should be added as separate validation engines, not mixed into the Window Validation engine.

Possible future modules:

- Door Validation
- Supplier Order Validation
- Procurement Validation
- Delivery Verification
- Installation Verification
- Change Orders
- Rough Framing Takeoff

### Future Module: Rough Framing Takeoff

Goal:

Estimate preliminary lumber quantities from wall dimensions and framing notes.

Scope:

- Extract exterior and interior wall lengths from floor plans.
- Identify wall types where possible.
- Apply stud spacing assumptions such as 16" OC unless otherwise specified.
- Account for top plates, bottom plates, corners, and rough opening allowances.
- Identify headers and beams as review-required items unless explicitly specified.
- Generate a rough framing material estimate for project manager review.

Important:

This module must not claim to create a final lumber order. It should produce a preliminary estimate with assumptions, confidence scores, and review flags.

## Assumptions

- The MVP runs locally.
- Users upload one blueprint PDF per analysis run.
- A default company is sufficient until authentication exists.
- Generated reports are local files for now.
- Window schedules vary significantly by architect and PDF source.
- Some PDFs have embedded table text; others require image reasoning.

## Outstanding Questions

- Which OpenAI Vision model should be used for production-grade extraction?
- What report format is best for construction managers: JSON, CSV, PDF, Google Sheets, or all of them?
- How should confidence scores be calibrated?
- How should the system handle partial drawing sets?
- What review UI is needed after the report format stabilizes?
- When should rendered page images be kept for auditability versus deleted?
- Which provider combinations produce the best balance of accuracy, maintainability, performance, operational cost, and scalability?
- What resource usage thresholds should trigger caching, batching, or provider switching?

## Planned Milestones

### Milestone 1: Project Foundation

- Initialize repository
- Add clean Python architecture
- Add configuration and local storage rules
- Add roadmap and documentation

### Milestone 2: Page-Level PDF Preflight

- Store original PDF
- Split into page records
- Detect embedded text by page
- Render temporary images only when needed
- Produce page manifest
- Track pages processed, images generated, storage impact, and processing time

### Milestone 3: Window Schedule Extraction

- Extract schedule rows from embedded text when possible
- Add OpenAI Vision adapter for image-only schedules
- Normalize window marks, quantities, dimensions, and notes

### Milestone 4: Plan Window Reference Extraction

- Identify floor plans and elevations
- Extract window references from embedded text when possible
- Use vision for visual window tags and symbols

### Milestone 5: Validation Engine

- Compare schedule entries against plan references
- Detect missing entries, unused entries, quantity mismatches, type mismatches, and low-confidence matches
- Generate structured validation report
- Include provider usage and resource estimates in validation reports

### Milestone 6: Review Workflow

- Add report review interface or export format
- Add user-facing confidence and evidence links
- Add project/run organization

## Living Document

This roadmap should be updated as the MVP reveals real drawing-set edge cases and product decisions.
