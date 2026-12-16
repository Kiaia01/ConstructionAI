import json
from pathlib import Path

from app.config import OpenAISettings, OCRSettings, Settings, StorageSettings
from app.services.openai_vision_service import OpenAIVisionService, VisionExtractionRequest


def test_openai_vision_service_parses_structured_window_references(tmp_path: Path) -> None:
    image_path = tmp_path / "page001.png"
    image_path.write_bytes(b"fake-image")
    settings = Settings(
        app_name="test",
        root_dir=tmp_path,
        default_company_id="c1",
        default_company_name="Company",
        uploads_dir=tmp_path / "uploads",
        reports_dir=tmp_path / "reports",
        temp_dir=tmp_path / "temp",
        data_dir=tmp_path / "data",
        storage=StorageSettings(False, 140, 1.0),
        openai=OpenAISettings("test-key", "gpt-4.1"),
        ocr=OCRSettings("none"),
    )
    service = OpenAIVisionService(settings)

    def fake_post_response(payload: dict[str, object]) -> dict[str, object]:
        assert payload["model"] == "gpt-4.1"
        return {
            "output_text": json.dumps(
                {
                    "plan_references": [
                        {
                            "mark": " w1 ",
                            "room_hint": "Kitchen",
                            "location_hint": "Rear elevation",
                            "reference_type": "window_mark",
                            "confidence": 0.82,
                            "evidence": ["W1 visible near Kitchen"],
                            "needs_review": False,
                            "review_reason": "",
                        },
                        {
                            "mark": "",
                            "room_hint": "",
                            "location_hint": "",
                            "reference_type": "uncertain",
                            "confidence": 0.5,
                            "evidence": [],
                            "needs_review": True,
                            "review_reason": "No legible mark",
                        },
                    ]
                }
            )
        }

    service._post_response = fake_post_response  # type: ignore[method-assign]

    references = service.extract_window_information(
        VisionExtractionRequest(image_path=image_path, page_number=7, task="Extract windows")
    )

    assert len(references) == 1
    assert references[0].mark == "W1"
    assert references[0].page_number == 7
    assert references[0].room_hint == "Kitchen"
    assert references[0].location_hint == "Rear elevation"
    assert references[0].evidence == ["W1 visible near Kitchen"]
    assert references[0].needs_review is False
    assert references[0].confidence == 0.82
