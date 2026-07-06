# Operational Cost and Resource Tracking Architecture

## Purpose

Construction AI POC is intended to become a commercial SaaS platform. Every significant feature should be evaluated for functionality, operational impact, and recurring resource consumption.

This document does not estimate vendor pricing. It tracks resource consumption, providers involved, and optimization opportunities.

## Design Principle

Every external dependency must be abstracted behind a provider interface.

Business logic must not depend directly on a specific vendor for:

- AI Providers
- Document Processing Providers
- OCR Providers
- Vision Analysis Providers
- Cloud Storage
- Databases
- Authentication
- Email
- Payment Processing

Provider implementations should be interchangeable with minimal business-logic changes.

## Provider Registry

The project maintains a provider registry in `app/services/provider_registry.py`.

Initial registry entries include:

| Provider | Type | Purpose | Usage Metric | Status |
|---|---|---|---|---|
| Embedded PDF Text | Document Processing | Machine-readable PDF text | Pages | Active |
| OpenAI | AI Vision & Reasoning | Image analysis and drawing interpretation | Images / Tokens | Active |
| Azure Document Intelligence | Document Processing | Scanned document processing | Pages | Optional |
| Amazon Textract | Document Processing | Scanned document processing | Pages | Optional |
| Google Document AI | Document Processing | Scanned document processing | Pages | Future |
| Mistral OCR | Document Processing | Scanned document processing | Pages | Future |
| Local File Storage | Storage | MVP uploaded PDFs and reports | Storage (GB) | Active |
| AWS S3 | Cloud Storage | Original PDFs and reports | Storage (GB) | Future |
| Azure Blob Storage | Cloud Storage | Original PDFs and reports | Storage (GB) | Future |
| SQLite | Database | MVP structured data | Database Size | Future |
| PostgreSQL | Database | Production structured data | Database Size | Future |
| SMTP / SendGrid | Email | Notifications | Emails Sent | Future |
| Stripe | Billing | Subscriptions | Transactions | Future |

## Resource Tracking

Each major workflow should estimate operational resource usage:

- AI Requests
- OCR Requests
- Pages Processed
- Pages Examined
- Pages Sent to AI
- Pages Sent to OCR
- Images Generated
- Temporary Storage
- Permanent Storage
- Database Growth
- Network Usage
- Processing Time
- Memory Usage
- CPU Usage
- Confidence Score
- Providers Used

The first implementation lives in `app/services/resource_tracking_service.py`.

## Operational Impact Assessment

Each feature should include an Operational Impact Assessment covering:

- Feature
- AI Usage
- OCR Usage
- Storage Impact
- CPU Impact
- Network Impact
- Complexity
- Scalability
- Alternative Approaches
- Recommended Approach

The first assessment is for Window Validation.

## Window Validation Assessment

| Category | Assessment |
|---|---|
| Feature | Window Validation |
| AI Usage | Medium |
| OCR Usage | Low |
| Storage Impact | Low |
| CPU Impact | Medium |
| Network Impact | Medium |
| Complexity | Medium |
| Scalability | High |

Recommended approach:

Use embedded text first, Vision for visual drawing interpretation, and pluggable OCR only as fallback. This balances accuracy, maintainability, performance, operational cost, and scalability.

## Cost Optimization Philosophy

The application should minimize recurring operational costs without sacrificing accuracy:

- Prefer embedded PDF text over OCR.
- Only render pages that require visual analysis.
- Delete temporary rendered images after processing.
- Avoid repeatedly processing unchanged documents.
- Reuse cached analysis whenever appropriate.
- Only send relevant pages to AI.

## Future Optimization Goals

- Caching previous analysis
- Incremental document processing
- Revision comparison
- Provider selection based on workload
- Automatic provider failover
- Batch processing optimization
- Usage analytics
- Customer usage reporting
- Cost forecasting

## Long-Term Goal

As the app grows, operational reporting should help answer:

- Which features provide the greatest customer value?
- Which providers are being utilized?
- Which workflows consume the most resources?
- Where are optimization opportunities?
- What is the operational cost profile before implementing new features?
