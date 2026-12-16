from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass, field
from pathlib import Path


@dataclass(frozen=True)
class VisionExtractionRequest:
    image_path: Path
    page_number: int
    task: str
    analysis_prompt: str = ""


@dataclass(frozen=True)
class VisionWindowReference:
    mark: str
    page_number: int
    room_hint: str = ""
    location_hint: str = ""
    reference_type: str = "window_mark"
    confidence: float = 0.0
    evidence: list[str] = field(default_factory=list)
    needs_review: bool = False
    review_reason: str = ""


class VisionAnalysisProvider(ABC):
    """Provider boundary for visual drawing interpretation."""

    provider_name = "vision-analysis-provider"

    @abstractmethod
    def is_configured(self) -> bool:
        """Return whether this provider can make live analysis calls."""

    @abstractmethod
    def extract_window_information(self, request: VisionExtractionRequest) -> list[VisionWindowReference]:
        """Return structured window references from a rendered drawing page."""
