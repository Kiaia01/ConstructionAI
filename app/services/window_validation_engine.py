from __future__ import annotations

from collections import Counter, defaultdict

from app.models.window import WindowPlanReference, WindowScheduleEntry, WindowValidationFinding


class WindowValidationEngine:
    """Compares Window Schedule entries with window references found on plans."""

    def validate(
        self,
        schedule_entries: list[WindowScheduleEntry],
        plan_references: list[WindowPlanReference],
    ) -> list[WindowValidationFinding]:
        findings: list[WindowValidationFinding] = []
        schedule_by_mark = {entry.mark: entry for entry in schedule_entries}
        plan_counts = Counter(reference.mark for reference in plan_references)
        references_by_mark: dict[str, list[WindowPlanReference]] = defaultdict(list)
        for reference in plan_references:
            references_by_mark[reference.mark].append(reference)

        for mark, plan_quantity in sorted(plan_counts.items()):
            if mark not in schedule_by_mark:
                findings.append(
                    WindowValidationFinding(
                        finding_type="missing_schedule_entry",
                        mark=mark,
                        message=f"{mark} appears on the plans but was not found in the Window Schedule.",
                        severity="high",
                        confidence=0.7,
                        plan_quantity=plan_quantity,
                        evidence=self._reference_evidence(references_by_mark[mark]),
                    )
                )

        for mark, entry in sorted(schedule_by_mark.items()):
            plan_quantity = plan_counts.get(mark, 0)
            if plan_quantity == 0:
                findings.append(
                    WindowValidationFinding(
                        finding_type="unused_schedule_entry",
                        mark=mark,
                        message=f"{mark} appears in the Window Schedule but was not found on the plans.",
                        severity="medium",
                        confidence=0.65,
                        schedule_quantity=entry.quantity,
                        plan_quantity=0,
                        evidence=[f"Schedule page {entry.source_page}" if entry.source_page else "Window Schedule"],
                    )
                )
            elif entry.quantity is not None and entry.quantity != plan_quantity:
                findings.append(
                    WindowValidationFinding(
                        finding_type="quantity_mismatch",
                        mark=mark,
                        message=f"{mark} has schedule quantity {entry.quantity}, but {plan_quantity} references were found.",
                        severity="high",
                        confidence=0.75,
                        schedule_quantity=entry.quantity,
                        plan_quantity=plan_quantity,
                        evidence=self._reference_evidence(references_by_mark[mark]),
                    )
                )

        for reference in plan_references:
            if reference.needs_review or (0.0 < reference.confidence < 0.6):
                findings.append(
                    WindowValidationFinding(
                        finding_type="low_confidence_plan_reference",
                        mark=reference.mark,
                        message=(
                            f"{reference.mark} on page {reference.page_number} needs review"
                            + (f": {reference.review_reason}" if reference.review_reason else ".")
                        ),
                        severity="review",
                        confidence=reference.confidence,
                        plan_quantity=plan_counts.get(reference.mark, 0),
                        evidence=reference.evidence or [f"Page {reference.page_number}"],
                    )
                )

        return findings

    @staticmethod
    def _reference_evidence(references: list[WindowPlanReference]) -> list[str]:
        evidence: list[str] = []
        for reference in references:
            page = f"Page {reference.page_number}"
            context = reference.room_hint or reference.location_hint
            source = reference.source.replace("_", " ")
            if context:
                evidence.append(f"{page}: {reference.mark} near {context} ({source})")
            else:
                evidence.append(f"{page}: {reference.mark} ({source})")
            evidence.extend(reference.evidence)
        return evidence[:8]
