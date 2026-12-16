from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(frozen=True)
class WindowScheduleEntry:
    company_id: str
    project_id: str
    document_id: str
    mark: str
    quantity: int | None
    width: str = ""
    height: str = ""
    window_type: str = ""
    model: str = ""
    notes: str = ""
    source_page: int | None = None
    confidence: float = 0.0
    additional_specs: dict[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class WindowPlanReference:
    company_id: str
    project_id: str
    document_id: str
    mark: str
    page_number: int
    room_hint: str = ""
    location_hint: str = ""
    reference_type: str = "window_mark"
    x: float | None = None
    y: float | None = None
    nearest_rooms: list[str] = field(default_factory=list)
    source: str = "unknown"
    confidence: float = 0.0
    evidence: list[str] = field(default_factory=list)
    needs_review: bool = False
    review_reason: str = ""


@dataclass(frozen=True)
class WindowValidationFinding:
    finding_type: str
    mark: str
    message: str
    severity: str
    confidence: float
    schedule_quantity: int | None = None
    plan_quantity: int | None = None
    evidence: list[str] = field(default_factory=list)
