# Construction AI POC

Construction AI POC is the starting point for a future SaaS platform that helps construction teams review architectural drawing sets.

The first MVP module is intentionally narrow:

**Window Schedule Validation**

The application will validate whether windows shown on architectural plans are properly represented in the Window Schedule and identify likely discrepancies.

## Current Scope

- Python-only local MVP
- Multi-tenant-ready object model
- Default company for local use
- Uploaded PDF storage
- Page-level PDF preflight
- Embedded-text-first extraction
- Rendered page images only when visual understanding is required
- Window schedule validation report
- Provider registry and resource usage reporting

No authentication, billing, database server, door validation, or procurement modules are included yet.

## Project Structure

```text
app/
    services/       Business logic and processing services
    models/         Core data models
    routes/         CLI or future API entry points
    utils/          Shared utilities

config/             Configuration files
data/               Local structured data and future database storage
uploads/            Uploaded PDFs, ignored by Git
reports/            Generated validation reports, ignored by Git except .gitkeep
temp/               Temporary processing files, ignored by Git
tests/              Test suite
docs/               Architecture and design notes
archive/            Archived local artifacts, ignored by Git except .gitkeep
```

## Processing Philosophy

This is not intended to become an OCR application.

The target product is an AI Project Engineer that can understand construction documents, validate plan information, and assist project managers with plan review.

The processing priority is:

```text
1. Extract embedded PDF text when available.
2. Use OpenAI Vision for floor plans, elevations, symbols, and visual relationships.
3. If no embedded text is available and searchable text is still needed, use a pluggable OCR provider for scanned pages.
```

OCR is optional fallback infrastructure, not the primary engine.

Supported OCR provider boundaries are:

- Azure Document Intelligence
- Amazon Textract
- Google Document AI
- Mistral OCR

## Local Usage

Install dependencies:

```bash
python3 -m pip install -r requirements.txt
```

Analyze a PDF:

```bash
python3 -m app.routes.cli analyze uploads/example.pdf --project-id demo-project --project-name "Demo Project"
```

The MVP report will be written under `reports/`.

## Data Rules

- Store original uploaded PDFs locally.
- Keep extracted structured data and validation reports.
- Do not permanently store rendered page images unless configured.
- Do not commit uploaded customer files, temporary files, secrets, or generated reports.

## Operational Awareness

The app tracks provider usage and estimated resource consumption without estimating vendor pricing.

Each major workflow should report:

- Providers used
- Pages processed
- Pages sent to AI
- Pages sent to OCR
- Images generated
- Temporary and permanent storage impact
- Processing time

See [Operational Cost Architecture](docs/OPERATIONAL_COST_ARCHITECTURE.md).

## Status

This repository is initialized as a professional Python application scaffold. The Window Validation engine is the first module and should remain the only construction module until the MVP is reliable.
