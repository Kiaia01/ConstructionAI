from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


@dataclass(frozen=True)
class Company:
    company_id: str
    name: str


@dataclass(frozen=True)
class Project:
    company_id: str
    project_id: str
    name: str


@dataclass(frozen=True)
class Document:
    company_id: str
    project_id: str
    document_id: str
    original_filename: str
    stored_pdf_path: Path
    created_at: str = field(default_factory=utc_now)


@dataclass(frozen=True)
class ReviewRun:
    company_id: str
    project_id: str
    document_id: str
    run_id: str
    name: str
    analysis_prompt: str = ""
    created_at: str = field(default_factory=utc_now)


@dataclass
class PageRecord:
    company_id: str
    project_id: str
    document_id: str
    page_number: int
    page_pdf_path: Path
    text_path: Path
    image_path: Path | None
    has_embedded_text: bool
    text_chars: int
    text_status: str
