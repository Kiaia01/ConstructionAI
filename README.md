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
- OpenAI Vision provider boundary for visual plan/elevation interpretation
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

Create a local `.env` file:

```bash
OPENAI_API_KEY=your_openai_platform_key
OPENAI_VISION_MODEL=gpt-4.1
PDFTOPPM_PATH=
```

`PDFTOPPM_PATH` is optional when `pdftoppm` is already available on your system path.

Run the web preview:

```bash
python3 -m app.routes.web
```

Open the printed local URL, upload one blueprint PDF, and review the Windows module tabs:

- Window Schedule
- Plan Check
- Location Review
- Plan Occurrences
- Needs Review
- Validation Findings
- Diagnostics

Analyze a PDF:

```bash
python3 -m app.routes.cli analyze uploads/example.pdf --project-id demo-project --project-name "Demo Project"
```

Reports are written under `reports/`.

## Demo Workflow

The Windows module follows this flow:

1. Store the uploaded PDF locally.
2. Split the PDF into page records and extract embedded text when available.
3. Extract Window Schedule rows from embedded tables/text where possible.
4. Extract embedded-text window marks from non-schedule plan pages.
5. Render unreadable plan pages to PNG for visual analysis.
6. Send rendered PNG pages to the configured Vision Analysis Provider.
7. Convert Vision results into `WindowPlanReference` records with confidence, evidence, and review flags.
8. Compare schedule entries against plan occurrences.
9. Show clear review tables for found marks, missing schedule entries, not-found-on-plan entries, quantity mismatches, and uncertain items.

OCR remains optional fallback infrastructure only.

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

## CRM preview

The CRM preview runs separately from blueprint review. Set `SUPABASE_URL` to
your Supabase API base URL and `SUPABASE_PUBLISHABLE_KEY` to its publishable
or legacy anon key in `.env`. The project needs the CRM migrations applied, a Supabase
Auth user with a password, and an active company membership. An admin can
manage employees. Admins and reviewers can manage customers, projects,
vendors, supplier accounts, and contacts.

```bash
python3 -m app.routes.crm
```

Open `http://127.0.0.1:8767`. Choose a company if you have more than one,
then use the section navigation to add or find a record. Click a record name
to view its details. Use **Edit** to make changes. This preview runs on
loopback and uses the signed-in user's access token for Supabase requests.

Use **Suppliers** and **Subcontractors** to browse a shared business directory.
A business can appear in both, and subcontractors can have a trade.
Create people in **Contacts**, then use **Add contact** on a customer,
vendor, or project detail page to search and link existing people. Choose a
primary contact from linked people on a customer or vendor detail page.
On a project, **Select primary employee** sets its only primary person.
Additional project contacts remain available through the project's contact list.

Project statuses are **Active**, **In Progress**, **Abandoned**, and **Blank**.
All four are selectable and labeled in project pickers. Other CRM records
with an Active/Inactive status can still be archived by setting **Inactive**.
