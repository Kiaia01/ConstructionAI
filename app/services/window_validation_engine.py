from __future__ import annotations

from collections import Counter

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
                    )
                )

        return findings
