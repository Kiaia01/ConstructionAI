from __future__ import annotations

import json
from pathlib import Path

from app.models.report import ValidationReport


class ReportService:
    """Writes validation reports to local files."""

    def write_json_report(self, report: ValidationReport, output_dir: Path) -> Path:
        output_dir.mkdir(parents=True, exist_ok=True)
        path = output_dir / "window_validation_report.json"
        path.write_text(json.dumps(report.to_dict(), indent=2, default=str), encoding="utf-8")
        return path
