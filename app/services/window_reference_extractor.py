from __future__ import annotations

import re
from collections import Counter

from app.models.core import Document, PageRecord
from app.models.window import WindowPlanReference


WINDOW_REF = re.compile(r"\bW\d+-\d+\b|\bW-\d+\b|\bW\d+\b")


class WindowReferenceExtractor:
    """Extracts window references from plan pages using embedded text first."""

    def extract(self, document: Document, pages: list[PageRecord]) -> list[WindowPlanReference]:
        references: list[WindowPlanReference] = []
        for page in pages:
            if not page.has_embedded_text:
                continue
            text = page.text_path.read_text(encoding="utf-8", errors="ignore")
            for match in WINDOW_REF.finditer(text.upper()):
                references.append(
                    WindowPlanReference(
                        company_id=document.company_id,
                        project_id=document.project_id,
                        document_id=document.document_id,
                        mark=match.group(0),
                        page_number=page.page_number,
                        source="embedded_text",
                        confidence=0.65,
                    )
                )
        return references

    @staticmethod
    def counts(references: list[WindowPlanReference]) -> Counter[str]:
        return Counter(reference.mark for reference in references)
