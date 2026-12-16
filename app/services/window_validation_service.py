from __future__ import annotations

from pathlib import Path
from time import perf_counter

from app.config import Settings
from app.models.report import ValidationReport
from app.models.core import Document, ReviewRun
from app.models.window import WindowPlanReference
from app.services.openai_vision_service import OpenAIVisionService, VisionExtractionRequest
from app.services.ocr_provider_factory import create_ocr_provider
from app.services.pdf_preflight_service import PdfPreflightService
from app.services.provider_registry import ProviderRegistry
from app.services.report_service import ReportService
from app.services.resource_tracking_service import ResourceTrackingService
from app.services.window_location_review_service import WindowLocationReviewService
from app.services.window_reference_extractor import WindowReferenceExtractor
from app.services.window_schedule_extractor import WindowScheduleExtractor
from app.services.window_validation_engine import WindowValidationEngine


class WindowValidationService:
    """Coordinates the Window Schedule Validation MVP workflow."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.preflight = PdfPreflightService(settings)
        self.schedule_extractor = WindowScheduleExtractor()
        self.reference_extractor = WindowReferenceExtractor()
        self.location_review = WindowLocationReviewService()
        self.validation_engine = WindowValidationEngine()
        self.report_service = ReportService()
        self.vision_service = OpenAIVisionService(settings)
        self.ocr_provider = create_ocr_provider(settings.ocr.provider)
        self.provider_registry = ProviderRegistry()
        self.resource_tracking = ResourceTrackingService()

    def analyze(self, document: Document, run: ReviewRun, run_dir: Path) -> Path:
        started_at = perf_counter()
        page_records = self.preflight.prepare_document(document, run_dir / "preflight")
        try:
            schedule_entries = self.schedule_extractor.extract(document, page_records)
            schedule_pages = {entry.source_page for entry in schedule_entries if entry.source_page}
            plan_references = self.reference_extractor.extract(document, page_records, excluded_pages=schedule_pages)

            image_pages = [
                page
                for page in page_records
                if not page.has_embedded_text and page.image_path and page.page_number not in schedule_pages
            ]
            vision_errors: list[dict[str, object]] = []
            pages_sent_to_ai = 0
            if image_pages and self.vision_service.is_configured():
                for page in image_pages:
                    pages_sent_to_ai += 1
                    try:
                        vision_references = self.vision_service.extract_window_information(
                            VisionExtractionRequest(
                                image_path=page.image_path,
                                page_number=page.page_number,
                                task="Extract visible window plan references and location hints.",
                                analysis_prompt=run.analysis_prompt,
                            )
                        )
                    except Exception as exc:
                        vision_errors.append(
                            {
                                "page_number": page.page_number,
                                "error": f"{type(exc).__name__}: {exc}",
                            }
                        )
                        continue

                    plan_references.extend(
                        WindowPlanReference(
                            company_id=document.company_id,
                            project_id=document.project_id,
                            document_id=document.document_id,
                            mark=reference.mark,
                            page_number=reference.page_number,
                            room_hint=reference.room_hint,
                            location_hint=reference.location_hint,
                            reference_type=reference.reference_type,
                            nearest_rooms=[],
                            source="openai_vision",
                            confidence=reference.confidence,
                            evidence=reference.evidence,
                            needs_review=reference.needs_review,
                            review_reason=reference.review_reason,
                        )
                        for reference in vision_references
                    )

            findings = self.validation_engine.validate(schedule_entries, plan_references)

            image_required_pages = [page.page_number for page in page_records if not page.has_embedded_text]
            pages_sent_to_ocr = 0
            plan_occurrences = self._plan_occurrence_rows(plan_references)
            plan_check_rows = self._plan_check_rows(schedule_entries, plan_references)
            location_review = self.location_review.build_location_review(schedule_entries, plan_references)
            validation_findings = self._validation_finding_rows(findings)
            summary = {
                "company_id": run.company_id,
                "project_id": run.project_id,
                "document_id": run.document_id,
                "run_id": run.run_id,
                "schedule_entries": len(schedule_entries),
                "plan_references": len(plan_references),
                "findings": len(findings),
                "page_count": len(page_records),
                "pages_examined": len(page_records),
                "embedded_text_pages": len([page for page in page_records if page.has_embedded_text]),
                "image_required_pages": len(image_required_pages),
                "temporary_images_created": len([page for page in page_records if page.image_path]),
                "schedule_pages": sorted(schedule_pages),
                "vision_required": bool(image_required_pages),
                "vision_configured": self.vision_service.is_configured(),
                "vision_pages_sent": pages_sent_to_ai,
                "vision_errors": vision_errors,
                "ocr_provider": self.ocr_provider.provider_name,
                "ocr_is_primary_engine": False,
                "provider_registry": [provider.__dict__ for provider in self.provider_registry.list()],
                "plan_occurrences": plan_occurrences,
                "plan_check": plan_check_rows,
                "location_review": location_review,
                "validation_findings": validation_findings,
                "vision_note": self._vision_note(image_required_pages, pages_sent_to_ai, vision_errors),
                "ocr_note": (
                    "OCR is configured as an optional fallback only. It is not the primary extraction or reasoning engine."
                ),
            }
            processing_time = perf_counter() - started_at
            resource_usage = self.resource_tracking.estimate_window_validation_run(
                page_records=page_records,
                ai_pages=pages_sent_to_ai,
                ocr_pages=pages_sent_to_ocr,
                processing_time_seconds=processing_time,
            )
            report = ValidationReport(
                run=run,
                summary=summary,
                schedule_entries=schedule_entries,
                plan_references=plan_references,
                findings=findings,
                resource_usage=resource_usage,
                operational_impact=self.resource_tracking.window_validation_impact_assessment(),
            )
            report_path = self.report_service.write_json_report(report, run_dir)
            report.resource_usage = self.resource_tracking.estimate_window_validation_run(
                page_records=page_records,
                report_path=report_path,
                ai_pages=pages_sent_to_ai,
                ocr_pages=pages_sent_to_ocr,
                processing_time_seconds=processing_time,
            )
            return self.report_service.write_json_report(report, run_dir)
        finally:
            if not self.settings.storage.permanent_page_images:
                self.preflight.delete_temporary_images(page_records)

    def _vision_note(self, image_required_pages: list[int], pages_sent_to_ai: int, errors: list[dict[str, object]]) -> str:
        if not image_required_pages:
            return ""
        if not self.vision_service.is_configured():
            return "Some pages require OpenAI Vision extraction, but OPENAI_API_KEY is not configured."
        if errors:
            return "OpenAI Vision extraction ran for rendered pages, but one or more pages returned errors."
        if pages_sent_to_ai:
            return "OpenAI Vision extraction ran for rendered pages and added structured plan references."
        return "Some pages require OpenAI Vision extraction, but no rendered page image was available."

    @staticmethod
    def _plan_occurrence_rows(plan_references: list[WindowPlanReference]) -> list[dict[str, object]]:
        rows: list[dict[str, object]] = []
        for reference in sorted(plan_references, key=lambda item: (item.mark, item.page_number, item.source)):
            rows.append(
                {
                    "mark": reference.mark,
                    "page_number": reference.page_number,
                    "room_hint": reference.room_hint,
                    "location_hint": reference.location_hint,
                    "source": "Vision" if reference.source == "openai_vision" else "Embedded text",
                    "confidence": reference.confidence,
                    "status": "Needs Review" if reference.needs_review or reference.confidence < 0.6 else "Found on Plans",
                    "evidence": "; ".join(reference.evidence),
                }
            )
        return rows

    @staticmethod
    def _plan_check_rows(
        schedule_entries: list,
        plan_references: list[WindowPlanReference],
    ) -> list[dict[str, object]]:
        plan_counts: dict[str, int] = {}
        plan_pages: dict[str, set[int]] = {}
        schedule_by_mark = {entry.mark: entry for entry in schedule_entries}
        for reference in plan_references:
            plan_counts[reference.mark] = plan_counts.get(reference.mark, 0) + 1
            plan_pages.setdefault(reference.mark, set()).add(reference.page_number)

        rows: list[dict[str, object]] = []
        for mark in sorted(set(schedule_by_mark) | set(plan_counts)):
            entry = schedule_by_mark.get(mark)
            schedule_quantity = entry.quantity if entry else None
            plan_quantity = plan_counts.get(mark, 0)
            if entry is None:
                status = "Missing from Schedule"
            elif plan_quantity == 0:
                status = "Not Found on Plans"
            elif schedule_quantity is None:
                status = "Needs Review"
            elif schedule_quantity == plan_quantity:
                status = "Found on Plans"
            else:
                status = "Quantity Mismatch"
            rows.append(
                {
                    "mark": mark,
                    "schedule_quantity": "" if schedule_quantity is None else schedule_quantity,
                    "plan_quantity": plan_quantity,
                    "plan_pages": ", ".join(str(page) for page in sorted(plan_pages.get(mark, set()))),
                    "status": status,
                }
            )
        return rows

    @staticmethod
    def _validation_finding_rows(findings: list) -> list[dict[str, object]]:
        rows: list[dict[str, object]] = []
        for finding in findings:
            rows.append(
                {
                    "type": finding.finding_type,
                    "mark": finding.mark,
                    "severity": "Needs Review" if finding.severity == "review" else finding.severity.title(),
                    "confidence": finding.confidence,
                    "message": finding.message,
                    "evidence": "; ".join(finding.evidence),
                }
            )
        return rows
