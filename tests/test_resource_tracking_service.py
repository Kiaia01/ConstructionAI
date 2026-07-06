from pathlib import Path

from app.services.resource_tracking_service import ResourceTrackingService


def test_window_validation_impact_assessment_has_no_pricing() -> None:
    assessment = ResourceTrackingService.window_validation_impact_assessment()

    text = str(assessment.to_dict()).lower()
    assert "price" not in text
    assert "dollar" not in text
    assert assessment.feature == "Window Validation"


def test_missing_path_size_is_zero() -> None:
    assert ResourceTrackingService._path_size_mb(Path("does-not-exist")) == 0.0
