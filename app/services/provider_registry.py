from __future__ import annotations

from app.models.operations import ProviderRegistration


class ProviderRegistry:
    """Registry of external providers and internal provider interfaces."""

    def __init__(self) -> None:
        self._providers = self._default_providers()

    def list(self) -> list[ProviderRegistration]:
        return list(self._providers)

    def active_provider_names(self) -> list[str]:
        return [provider.provider_name for provider in self._providers if provider.status.lower() == "active"]

    @staticmethod
    def _default_providers() -> list[ProviderRegistration]:
        return [
            ProviderRegistration("Embedded PDF Text", "Document Processing", "Machine-readable PDF text", "Pages", "Active"),
            ProviderRegistration("OpenAI", "Vision Analysis Provider", "Image analysis and drawing interpretation", "Images / Tokens", "Active"),
            ProviderRegistration("Azure Document Intelligence", "Document Processing", "Scanned document processing", "Pages", "Optional"),
            ProviderRegistration("Amazon Textract", "Document Processing", "Scanned document processing", "Pages", "Optional"),
            ProviderRegistration("Google Document AI", "Document Processing", "Scanned document processing", "Pages", "Future"),
            ProviderRegistration("Mistral OCR", "Document Processing", "Scanned document processing", "Pages", "Future"),
            ProviderRegistration("Local File Storage", "Storage", "MVP uploaded PDFs and reports", "Storage (GB)", "Active"),
            ProviderRegistration("AWS S3", "Cloud Storage", "Original PDFs and reports", "Storage (GB)", "Future"),
            ProviderRegistration("Azure Blob Storage", "Cloud Storage", "Original PDFs and reports", "Storage (GB)", "Future"),
            ProviderRegistration("SQLite", "Database", "MVP structured data", "Database Size", "Future"),
            ProviderRegistration("PostgreSQL", "Database", "Production structured data", "Database Size", "Future"),
            ProviderRegistration("SMTP / SendGrid", "Email", "Notifications", "Emails Sent", "Future"),
            ProviderRegistration("Stripe", "Billing", "Subscriptions", "Transactions", "Future"),
        ]
