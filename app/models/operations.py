from __future__ import annotations

from dataclasses import asdict, dataclass, field


@dataclass(frozen=True)
class ProviderRegistration:
    provider_name: str
    provider_type: str
    purpose: str
    usage_metric: str
    status: str


@dataclass
class ResourceUsageEstimate:
    ai_requests: int = 0
    ocr_requests: int = 0
    pages_processed: int = 0
    pages_examined: int = 0
    pages_sent_to_ai: int = 0
    pages_sent_to_ocr: int = 0
    images_generated: int = 0
    temporary_storage_mb: float = 0.0
    permanent_storage_mb: float = 0.0
    database_growth_kb: float = 0.0
    network_usage_mb: float = 0.0
    processing_time_seconds: float = 0.0
    memory_usage_mb: float = 0.0
    cpu_usage_units: float = 0.0
    confidence_score: float = 0.0
    providers_used: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, object]:
        return asdict(self)


@dataclass(frozen=True)
class OperationalImpactAssessment:
    feature: str
    ai_usage: str
    ocr_usage: str
    storage_impact: str
    cpu_impact: str
    network_impact: str
    complexity: str
    scalability: str
    alternative_approaches: list[str]
    recommendation: str

    def to_dict(self) -> dict[str, object]:
        return asdict(self)
