from __future__ import annotations

from pathlib import Path

from app.models.core import PageRecord
from app.models.operations import OperationalImpactAssessment, ResourceUsageEstimate


class ResourceTrackingService:
    """Estimates operational resource usage without estimating vendor pricing."""

    def estimate_window_validation_run(
        self,
        page_records: list[PageRecord],
        report_path: Path | None = None,
        ai_pages: int = 0,
        ocr_pages: int = 0,
        processing_time_seconds: float = 0.0,
    ) -> ResourceUsageEstimate:
        images_generated = len([page for page in page_records if page.image_path])
        temporary_storage_mb = sum(self._path_size_mb(page.image_path) for page in page_records if page.image_path)
        permanent_storage_mb = sum(self._path_size_mb(page.page_pdf_path) for page in page_records)
        if report_path:
            permanent_storage_mb += self._path_size_mb(report_path)

        providers = ["Embedded PDF Text", "Local File Storage"]
        if ai_pages:
            providers.append("OpenAI Vision")
        if ocr_pages:
            providers.append("Configured DocumentProcessingProvider")

        confidence_score = 0.5
        if page_records:
            confidence_score = 0.7 if ai_pages == 0 else 0.65

        return ResourceUsageEstimate(
            ai_requests=ai_pages,
            ocr_requests=ocr_pages,
            pages_processed=len(page_records),
            pages_examined=len(page_records),
            pages_sent_to_ai=ai_pages,
            pages_sent_to_ocr=ocr_pages,
            images_generated=images_generated,
            temporary_storage_mb=round(temporary_storage_mb, 3),
            permanent_storage_mb=round(permanent_storage_mb, 3),
            database_growth_kb=0.0,
            network_usage_mb=0.0,
            processing_time_seconds=round(processing_time_seconds, 3),
            memory_usage_mb=0.0,
            cpu_usage_units=float(len(page_records) + images_generated),
            confidence_score=confidence_score,
            providers_used=providers,
        )

    @staticmethod
    def window_validation_impact_assessment() -> OperationalImpactAssessment:
        return OperationalImpactAssessment(
            feature="Window Validation",
            ai_usage="Medium",
            ocr_usage="Low",
            storage_impact="Low",
            cpu_impact="Medium",
            network_impact="Medium",
            complexity="Medium",
            scalability="High",
            alternative_approaches=[
                "Use embedded PDF text only when schedules and plan marks are machine-readable.",
                "Send only identified schedule/floor-plan/elevation pages to Vision instead of the full drawing set.",
                "Use OCR only for scanned pages where searchable text or metadata is needed.",
                "Cache document preflight results to avoid repeated processing of unchanged PDFs.",
            ],
            recommendation=(
                "Use embedded text first, Vision for visual drawing interpretation, and pluggable OCR only as fallback. "
                "This balances accuracy, maintainability, performance, operational cost, and scalability."
            ),
        )

    @staticmethod
    def _path_size_mb(path: Path | None) -> float:
        if not path or not path.exists():
            return 0.0
        return path.stat().st_size / (1024 * 1024)
