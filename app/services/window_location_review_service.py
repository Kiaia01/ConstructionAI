from __future__ import annotations

import re
from collections import defaultdict

from app.models.window import WindowPlanReference, WindowScheduleEntry


ROOM_ALIASES = {
    "BATH": {"BATH", "SHOWER", "TOILET", "POWDER"},
    "BEDROOM": {"BEDROOM", "BEDROOMS", "MBR", "MASTER"},
    "CLOSET": {"CLOSET", "WIC"},
    "DINING": {"DINING"},
    "ENTRY": {"ENTRY", "FOYER", "PORCH"},
    "GARAGE": {"GARAGE"},
    "HALL": {"HALL"},
    "KITCHEN": {"KITCHEN", "PANTRY"},
    "LIVING": {"LIVING", "GREAT"},
    "OFFICE": {"OFFICE", "STUDY"},
    "PATIO": {"PATIO", "DECK"},
}


class WindowLocationReviewService:
    """Compares schedule location hints with plan-side context."""

    def build_location_review(
        self,
        schedule_entries: list[WindowScheduleEntry],
        plan_references: list[WindowPlanReference],
    ) -> list[dict[str, object]]:
        references_by_mark: dict[str, list[WindowPlanReference]] = defaultdict(list)
        for reference in plan_references:
            references_by_mark[reference.mark].append(reference)

        rows: list[dict[str, object]] = []
        for entry in sorted(schedule_entries, key=lambda item: item.mark):
            references = references_by_mark.get(entry.mark, [])
            expected = self.extract_expected_locations(" ".join([entry.notes, entry.window_type, entry.model]))
            visible_labels = self._visible_location_labels(references)
            visible_canonical = self._canonical_locations(visible_labels)

            if not references:
                status = "Needs Review"
                note = "Window mark was not found on plan or elevation pages."
            elif not expected:
                status = "Needs Review"
                note = "Schedule row does not include a clear room or location hint."
            elif expected & visible_canonical:
                status = "Found on Plans"
                note = "Schedule location and plan-side location context appear related."
            elif visible_canonical:
                status = "Needs Review"
                note = "Plan-side location context does not clearly match the schedule row."
            else:
                status = "Needs Review"
                note = "No nearby room, elevation, or area hint was extracted for this mark."

            rows.append(
                {
                    "mark": entry.mark,
                    "schedule_hint": ", ".join(sorted(expected)),
                    "plan_pages": ", ".join(str(page) for page in sorted({ref.page_number for ref in references})),
                    "plan_location_hints": ", ".join(sorted(visible_labels)),
                    "status": status,
                    "review_note": note,
                }
            )

        for mark in sorted(set(references_by_mark) - {entry.mark for entry in schedule_entries}):
            references = references_by_mark[mark]
            rows.append(
                {
                    "mark": mark,
                    "schedule_hint": "",
                    "plan_pages": ", ".join(str(page) for page in sorted({ref.page_number for ref in references})),
                    "plan_location_hints": ", ".join(sorted(self._visible_location_labels(references))),
                    "status": "Missing from Schedule",
                    "review_note": "This mark was found on the plans but no schedule row was extracted.",
                }
            )

        return rows

    @staticmethod
    def extract_expected_locations(description: str) -> set[str]:
        cleaned = re.sub(r"[^A-Z0-9 ]+", " ", description.upper())
        cleaned = re.sub(r"([A-Z])(\d)", r"\1 \2", cleaned)
        tokens = set(cleaned.split())
        expected: set[str] = set()
        for canonical, aliases in ROOM_ALIASES.items():
            if tokens & aliases:
                expected.add(canonical)
        if "MBR" in tokens or "MASTER" in tokens:
            expected.update({"BEDROOM", "BATH", "CLOSET"})
        return expected

    @staticmethod
    def _visible_location_labels(references: list[WindowPlanReference]) -> set[str]:
        labels: set[str] = set()
        for reference in references:
            for value in [reference.room_hint, reference.location_hint, *reference.nearest_rooms]:
                cleaned = " ".join(str(value).upper().replace("/", " ").split())
                if cleaned:
                    labels.add(cleaned)
        return labels

    @staticmethod
    def _canonical_locations(labels: set[str]) -> set[str]:
        canonical_locations: set[str] = set()
        tokens = set()
        for label in labels:
            tokens.update(re.sub(r"[^A-Z0-9 ]+", " ", label).split())
        for canonical, aliases in ROOM_ALIASES.items():
            if tokens & aliases:
                canonical_locations.add(canonical)
        return canonical_locations
