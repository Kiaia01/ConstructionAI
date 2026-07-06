from __future__ import annotations

from dataclasses import asdict, dataclass, field

from app.models.core import ReviewRun
from app.models.operations import OperationalImpactAssessment, ResourceUsageEstimate
from app.models.window import WindowValidationFinding


@dataclass
class ValidationReport:
    run: ReviewRun
    summary: dict[str, object]
    findings: list[WindowValidationFinding] = field(default_factory=list)
    resource_usage: ResourceUsageEstimate | None = None
    operational_impact: OperationalImpactAssessment | None = None

    def to_dict(self) -> dict[str, object]:
        return {
            "run": asdict(self.run),
            "summary": self.summary,
            "findings": [asdict(finding) for finding in self.findings],
            "resource_usage": self.resource_usage.to_dict() if self.resource_usage else None,
            "operational_impact": self.operational_impact.to_dict() if self.operational_impact else None,
        }
