from __future__ import annotations

import re
from pathlib import Path

import pdfplumber

from app.models.core import Document, PageRecord
from app.models.window import WindowScheduleEntry


WINDOW_MARK = re.compile(r"\b[A-Z]?\d?[A-Z]-?\d+\b|\b[A-Z]\d+\b")


class WindowScheduleExtractor:
    """Extracts Window Schedule entries from embedded PDF text/tables."""

    def extract(self, document: Document, pages: list[PageRecord]) -> list[WindowScheduleEntry]:
        if not any(page.has_embedded_text for page in pages):
            return []

        rows: list[WindowScheduleEntry] = []
        try:
            with pdfplumber.open(document.stored_pdf_path) as pdf:
                for page_index, page in enumerate(pdf.pages):
                    for table in page.extract_tables():
                        rows.extend(self._extract_rows_from_table(document, page_index + 1, table))
        except Exception:
            return rows

        return self._deduplicate(rows)

    def _extract_rows_from_table(
        self, document: Document, page_number: int, table: list[list[str | None]]
    ) -> list[WindowScheduleEntry]:
        if not table:
            return []
        header = [self._clean(cell).lower() for cell in table[0]]
        header_text = " ".join(header)
        if "width" not in header_text or "height" not in header_text:
            return []
        if "window" not in header_text and "type" not in header_text and "number" not in header_text:
            return []

        entries: list[WindowScheduleEntry] = []
        for raw_row in table[1:]:
            values = [self._clean(cell) for cell in raw_row]
            row = dict(zip(header, values))
            mark = self._find_mark(row, values)
            if not mark:
                continue
            entries.append(
                WindowScheduleEntry(
                    company_id=document.company_id,
                    project_id=document.project_id,
                    document_id=document.document_id,
                    mark=mark,
                    quantity=self._quantity(row),
                    width=self._column(row, ["width", "unit frame size width"]),
                    height=self._column(row, ["height", "unit frame size height"]),
                    window_type=self._column(row, ["type", "style"]),
                    model=self._column(row, ["model", "model no.", "model no"]),
                    notes=self._column(row, ["notes", "description"]),
                    source_page=page_number,
                    confidence=0.8,
                    additional_specs={key: value for key, value in row.items() if value},
                )
            )
        return entries

    def _find_mark(self, row: dict[str, str], values: list[str]) -> str:
        for key in ["mark", "tag", "type", "number"]:
            if row.get(key):
                return row[key].upper().replace(" ", "")
        for value in values:
            cleaned = value.upper().replace(" ", "")
            if re.fullmatch(r"[A-Z]\d+|[A-Z]\d-\d+|[A-Z]\d+", cleaned):
                return cleaned
        return ""

    def _quantity(self, row: dict[str, str]) -> int | None:
        for key in ["qty", "quantity", "count"]:
            if row.get(key):
                try:
                    return int(row[key])
                except ValueError:
                    return None
        return None

    @staticmethod
    def _column(row: dict[str, str], names: list[str]) -> str:
        for name in names:
            if row.get(name):
                return row[name]
        return ""

    @staticmethod
    def _clean(value: str | None) -> str:
        if value is None:
            return ""
        return " ".join(value.replace("\n", " ").split())

    @staticmethod
    def _deduplicate(entries: list[WindowScheduleEntry]) -> list[WindowScheduleEntry]:
        seen: set[tuple[str, int | None]] = set()
        unique: list[WindowScheduleEntry] = []
        for entry in entries:
            key = (entry.mark, entry.source_page)
            if key not in seen:
                seen.add(key)
                unique.append(entry)
        return unique
