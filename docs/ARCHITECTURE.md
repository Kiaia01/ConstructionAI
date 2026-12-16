# Architecture Notes

## Primary Objects

- Company
- Project
- Document
- ReviewRun
- PageRecord
- WindowScheduleEntry
- WindowPlanReference
- WindowValidationFinding

Every major object includes or derives:

- `company_id`
- `project_id`
- `document_id`

## MVP Engine

The first validation module is `WindowValidationService`.

It coordinates:

1. Local storage
2. PDF preflight
3. Window schedule extraction
4. Plan window reference extraction
5. Vision analysis for rendered plan/elevation pages when visual interpretation is needed
6. Location review and validation findings
7. Report generation

## Extraction Priority

The application must not use OCR as the primary engine.

Priority order:

1. Extract embedded PDF text when available.
2. Use OpenAI Vision for floor plans, elevations, symbols, and visual relationships.
3. If no embedded text is available, use a pluggable OCR provider for scanned pages only when searchable text or metadata is required.

Vision providers are isolated behind `VisionAnalysisProvider` so visual extraction can improve without changing the window validation business logic. OpenAI is the active local MVP implementation through `OpenAIVisionService`.

OCR providers are isolated behind `OCRProvider` so implementations can be swapped without changing business logic.

Planned provider boundaries:

- Azure Document Intelligence
- Amazon Textract
- Google Document AI
- Mistral OCR

## Provider and Resource Tracking

External dependencies are tracked in a provider registry. Business logic should depend on provider interfaces, not vendor-specific SDKs or APIs.

Operational resource tracking is part of the architecture from the beginning. Reports should include resource usage estimates such as pages processed, images generated, AI requests, OCR requests, storage impact, processing time, and providers used.

See `docs/OPERATIONAL_COST_ARCHITECTURE.md`.

## Future Module Pattern

Future modules should follow the same pattern:

```text
Preflight -> Extract domain objects -> Validate -> Report
```

Examples:

- Door Validation
- Procurement Validation
- Delivery Verification

Do not merge future modules into the Window Validation engine.
