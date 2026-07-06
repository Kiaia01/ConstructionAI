from __future__ import annotations

import json
import multiprocessing as mp
import shutil
import subprocess
from pathlib import Path

from pypdf import PdfReader, PdfWriter

from app.config import Settings
from app.models.core import Document, PageRecord


def _extract_text_worker(pdf_path: str, page_index: int, queue: mp.Queue) -> None:
    try:
        reader = PdfReader(pdf_path)
        text = reader.pages[page_index].extract_text() or ""
        queue.put({"ok": True, "text": text})
    except Exception as exc:
        queue.put({"ok": False, "error": f"{type(exc).__name__}: {exc}"})


class PdfPreflightService:
    """Splits PDFs into page records and prepares text/image assets."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.pdftoppm = self._find_pdftoppm()

    def prepare_document(self, document: Document, work_dir: Path) -> list[PageRecord]:
        work_dir.mkdir(parents=True, exist_ok=True)
        pages_dir = work_dir / "pages"
        text_dir = work_dir / "text"
        image_dir = work_dir / "images"
        for directory in [pages_dir, text_dir, image_dir]:
            if directory.exists():
                shutil.rmtree(directory)
            directory.mkdir(parents=True, exist_ok=True)

        reader = PdfReader(str(document.stored_pdf_path))
        page_records: list[PageRecord] = []

        for index, page in enumerate(reader.pages):
            page_number = index + 1
            page_pdf = pages_dir / f"page{page_number:03d}.pdf"
            writer = PdfWriter()
            writer.add_page(page)
            with page_pdf.open("wb") as handle:
                writer.write(handle)

            text, status = self._extract_text_with_timeout(document.stored_pdf_path, index)
            normalized_text = " ".join(text.split())
            text_path = text_dir / f"page{page_number:03d}.txt"
            text_path.write_text(normalized_text, encoding="utf-8")

            has_text = len(normalized_text) >= 20
            image_path = None
            if not has_text:
                image_path = self.render_page(document.stored_pdf_path, page_number, image_dir)

            page_records.append(
                PageRecord(
                    company_id=document.company_id,
                    project_id=document.project_id,
                    document_id=document.document_id,
                    page_number=page_number,
                    page_pdf_path=page_pdf,
                    text_path=text_path,
                    image_path=image_path,
                    has_embedded_text=has_text,
                    text_chars=len(normalized_text),
                    text_status=status,
                )
            )

        self.write_manifest(work_dir / "page_manifest.json", page_records)
        if not self.settings.storage.permanent_page_images:
            self.delete_temporary_images(page_records)
        return page_records

    def render_page(self, pdf_path: Path, page_number: int, image_dir: Path) -> Path | None:
        if not self.pdftoppm:
            return None
        prefix = image_dir / f"page{page_number:03d}"
        subprocess.run(
            [
                str(self.pdftoppm),
                "-png",
                "-r",
                str(self.settings.storage.page_render_dpi),
                "-f",
                str(page_number),
                "-l",
                str(page_number),
                str(pdf_path),
                str(prefix),
            ],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        matches = sorted(image_dir.glob(f"page{page_number:03d}-*.png"))
        if not matches:
            return None
        final_path = image_dir / f"page{page_number:03d}.png"
        matches[0].replace(final_path)
        return final_path

    def delete_temporary_images(self, page_records: list[PageRecord]) -> None:
        for page in page_records:
            if page.image_path and page.image_path.exists():
                page.image_path.unlink()

    def _extract_text_with_timeout(self, pdf_path: Path, page_index: int) -> tuple[str, str]:
        queue: mp.Queue = mp.Queue()
        process = mp.Process(target=_extract_text_worker, args=(str(pdf_path), page_index, queue))
        process.start()
        process.join(self.settings.storage.embedded_text_timeout_seconds)
        if process.is_alive():
            process.terminate()
            process.join()
            return "", "timeout"
        if queue.empty():
            return "", "empty"
        result = queue.get()
        if not result.get("ok"):
            return "", str(result.get("error", "error"))
        return str(result.get("text", "")), "embedded"

    @staticmethod
    def write_manifest(path: Path, page_records: list[PageRecord]) -> None:
        data = {
            "page_count": len(page_records),
            "embedded_text_pages": len([page for page in page_records if page.has_embedded_text]),
            "image_required_pages": len([page for page in page_records if not page.has_embedded_text]),
            "pages": [
                {
                    "page_number": page.page_number,
                    "page_pdf_path": str(page.page_pdf_path),
                    "text_path": str(page.text_path),
                    "image_path": str(page.image_path) if page.image_path else "",
                    "has_embedded_text": page.has_embedded_text,
                    "text_chars": page.text_chars,
                    "text_status": page.text_status,
                }
                for page in page_records
            ],
        }
        path.write_text(json.dumps(data, indent=2), encoding="utf-8")

    @staticmethod
    def _find_pdftoppm() -> Path | None:
        import os

        configured = os.getenv("PDFTOPPM_PATH")
        if configured and Path(configured).exists():
            return Path(configured)
        system_path = shutil.which("pdftoppm")
        if system_path:
            return Path(system_path)
        return None
