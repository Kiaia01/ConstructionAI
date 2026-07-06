from app.models.window import WindowPlanReference, WindowScheduleEntry
from app.services.window_validation_engine import WindowValidationEngine


def test_quantity_mismatch_is_reported() -> None:
    schedule = [
        WindowScheduleEntry(
            company_id="c1",
            project_id="p1",
            document_id="d1",
            mark="W1",
            quantity=2,
        )
    ]
    references = [
        WindowPlanReference("c1", "p1", "d1", "W1", 1),
        WindowPlanReference("c1", "p1", "d1", "W1", 2),
        WindowPlanReference("c1", "p1", "d1", "W1", 3),
    ]

    findings = WindowValidationEngine().validate(schedule, references)

    assert len(findings) == 1
    assert findings[0].finding_type == "quantity_mismatch"
    assert findings[0].schedule_quantity == 2
    assert findings[0].plan_quantity == 3
