from __future__ import annotations

import json
import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv


ROOT_DIR = Path(__file__).resolve().parents[1]


@dataclass(frozen=True)
class StorageSettings:
    permanent_page_images: bool
    page_render_dpi: int
    embedded_text_timeout_seconds: float


@dataclass(frozen=True)
class OpenAISettings:
    api_key: str
    vision_model: str


@dataclass(frozen=True)
class OCRSettings:
    provider: str


@dataclass(frozen=True)
class Settings:
    app_name: str
    root_dir: Path
    default_company_id: str
    default_company_name: str
    uploads_dir: Path
    reports_dir: Path
    temp_dir: Path
    data_dir: Path
    storage: StorageSettings
    openai: OpenAISettings
    ocr: OCRSettings


def load_settings() -> Settings:
    load_dotenv(ROOT_DIR / ".env")
    defaults_path = ROOT_DIR / "config" / "defaults.json"
    defaults = json.loads(defaults_path.read_text(encoding="utf-8"))
    storage = defaults["storage"]
    openai = defaults["openai"]
    ocr = defaults["ocr"]

    return Settings(
        app_name=defaults["app_name"],
        root_dir=ROOT_DIR,
        default_company_id=os.getenv("DEFAULT_COMPANY_ID", defaults["default_company_id"]),
        default_company_name=os.getenv("DEFAULT_COMPANY_NAME", defaults["default_company_name"]),
        uploads_dir=ROOT_DIR / "uploads",
        reports_dir=ROOT_DIR / "reports",
        temp_dir=ROOT_DIR / "temp",
        data_dir=ROOT_DIR / "data",
        storage=StorageSettings(
            permanent_page_images=os.getenv("PERMANENT_PAGE_IMAGES", str(storage["permanent_page_images"])).lower()
            == "true",
            page_render_dpi=int(os.getenv("PAGE_RENDER_DPI", storage["page_render_dpi"])),
            embedded_text_timeout_seconds=float(
                os.getenv("EMBEDDED_TEXT_TIMEOUT_SECONDS", storage["embedded_text_timeout_seconds"])
            ),
        ),
        openai=OpenAISettings(
            api_key=os.getenv("OPENAI_API_KEY", ""),
            vision_model=os.getenv("OPENAI_VISION_MODEL", openai["vision_model"]),
        ),
        ocr=OCRSettings(provider=os.getenv("OCR_PROVIDER", ocr["provider"])),
    )
