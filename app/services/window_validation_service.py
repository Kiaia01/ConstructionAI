from __future__ import annotations

from pathlib import Path
from time import perf_counter

from app.config import Settings
from app.models.report import ValidationReport
from app.models.core import Document, ReviewRun
from app.services.openai_vision_service import OpenAIVisionService
from app.services.ocr_provider_factory import create_ocr_provider
from app.services.pdf_preflight_service import PdfPreflightService
from app.services.provider_registry import ProviderRegistry
from app.services.report_service import ReportService
from app.services.resource_tracking_service import ResourceTrackingService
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
        self.validation_engine = WindowValidationEngine()
        self.report_service = ReportService()
        self.vision_service = OpenAIVisionService(settings)
        self.ocr_provider = create_ocr_provider(settings.ocr.provider)
        self.provider_registry = ProviderRegistry()
        self.resource_tracking = ResourceTrackingService()

    def analyze(self, document: Document, run: ReviewRun, run_dir: Path) -> Path:
        started_at = perf_counter()
        page_records = self.preflight.prepare_document(document, run_dir / "preflight")
        schedule_entries = self.schedule_extractor.extract(document, page_records)
        plan_references = self.reference_extractor.extract(document, page_records)
        findings = self.validation_engine.validate(schedule_entries, plan_references)

        image_required_pages = [page.page_number for page in page_records if not page.has_embedded_text]
        pages_sent_to_ai = 0
        pages_sent_to_ocr = 0
        summary = {
            "company_id": run.company_id,
            "project_id": run.project_id,
            "document_id": run.document_id,
            "run_id": run.run_id,
            "schedule_entries": len(schedule_entries),
            "plan_references": len(plan_references),
            "findings": len(findings),
            "embedded_text_pages": len([page for page in page_records if page.has_embedded_text]),
            "image_required_pages": len(image_required_pages),
            "vision_required": bool(image_required_pages and not self.vision_service.is_configured()),
            "ocr_provider": self.ocr_provider.provider_name,
            "ocr_is_primary_engine": False,
            "provider_registry": [provider.__dict__ for provider in self.provider_registry.list()],
            "vision_note": (
                "Some pages require OpenAI Vision extraction. API calls are not wired in this scaffold yet."
                if image_required_pages
                else ""
            ),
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
