from __future__ import annotations

from app.services.ocr_provider import (
    AmazonTextractOCRProvider,
    AzureDocumentIntelligenceOCRProvider,
    GoogleDocumentAIOCRProvider,
    MistralOCRProvider,
    NullOCRProvider,
    OCRProvider,
)


def create_ocr_provider(provider_name: str) -> OCRProvider:
    providers: dict[str, type[OCRProvider]] = {
        "none": NullOCRProvider,
        "azure-document-intelligence": AzureDocumentIntelligenceOCRProvider,
        "amazon-textract": AmazonTextractOCRProvider,
        "google-document-ai": GoogleDocumentAIOCRProvider,
        "mistral-ocr": MistralOCRProvider,
    }
    return providers.get(provider_name, NullOCRProvider)()
