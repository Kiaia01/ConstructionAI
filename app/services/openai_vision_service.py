from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from app.config import Settings


@dataclass(frozen=True)
class VisionExtractionRequest:
    image_path: Path
    page_number: int
    task: str
    analysis_prompt: str = ""


class OpenAIVisionService:
    """Boundary for future OpenAI Vision reasoning over rendered plan pages."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def is_configured(self) -> bool:
        return bool(self.settings.openai.api_key)

    def extract_window_information(self, request: VisionExtractionRequest) -> dict[str, object]:
        """Return structured window data from a rendered page image.

        This is intentionally a boundary method. The MVP scaffold prepares image
        pages and records that Vision is required, but it does not make live API
        calls until credentials and schemas are finalized.
        """
        raise NotImplementedError("OpenAI Vision extraction is not wired yet.")
