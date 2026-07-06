from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass, field
from pathlib import Path


@dataclass(frozen=True)
class OCRRequest:
    image_path: Path
    page_number: int
    company_id: str
    project_id: str
    document_id: str
    purpose: str = "fallback_text_extraction"


@dataclass
class OCRResult:
    provider: str
    page_number: int
    text: str
    confidence: float
    metadata: dict[str, object] = field(default_factory=dict)


class OCRProvider(ABC):
    """Optional fallback for scanned pages when embedded text and Vision are insufficient."""

    provider_name: str = "ocr-provider"

    @abstractmethod
    def extract_text(self, request: OCRRequest) -> OCRResult:
        """Extract searchable text or metadata from a rendered page image."""


class AzureDocumentIntelligenceOCRProvider(OCRProvider):
    provider_name = "azure-document-intelligence"

    def extract_text(self, request: OCRRequest) -> OCRResult:
        raise NotImplementedError("Azure Document Intelligence OCR is not configured yet.")


class AmazonTextractOCRProvider(OCRProvider):
    provider_name = "amazon-textract"

    def extract_text(self, request: OCRRequest) -> OCRResult:
        raise NotImplementedError("Amazon Textract OCR is not configured yet.")


class GoogleDocumentAIOCRProvider(OCRProvider):
    provider_name = "google-document-ai"

    def extract_text(self, request: OCRRequest) -> OCRResult:
        raise NotImplementedError("Google Document AI OCR is not configured yet.")


class MistralOCRProvider(OCRProvider):
    provider_name = "mistral-ocr"

    def extract_text(self, request: OCRRequest) -> OCRResult:
        raise NotImplementedError("Mistral OCR is not configured yet.")


class NullOCRProvider(OCRProvider):
    provider_name = "none"

    def extract_text(self, request: OCRRequest) -> OCRResult:
        return OCRResult(provider=self.provider_name, page_number=request.page_number, text="", confidence=0.0)
