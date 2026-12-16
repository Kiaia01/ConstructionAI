from __future__ import annotations

import base64
import json
import mimetypes
import urllib.error
import urllib.request
from pathlib import Path

from app.config import Settings
from app.services.vision_provider import VisionAnalysisProvider, VisionExtractionRequest, VisionWindowReference
from app.services.window_mark_utils import normalize_window_mark


class OpenAIVisionService(VisionAnalysisProvider):
    """OpenAI Vision reasoning over rendered plan pages."""

    provider_name = "OpenAI"

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def is_configured(self) -> bool:
        return bool(self.settings.openai.api_key)

    def extract_window_information(self, request: VisionExtractionRequest) -> list[VisionWindowReference]:
        """Return structured window references found in a rendered page image."""
        if not self.is_configured():
            raise RuntimeError("OPENAI_API_KEY is required for OpenAI Vision extraction.")
        if not request.image_path.exists():
            raise FileNotFoundError(f"Rendered page image does not exist: {request.image_path}")

        payload = {
            "model": self.settings.openai.vision_model,
            "input": [
                {
                    "role": "system",
                    "content": (
                        "You are a residential construction plan reviewer extracting window references. "
                        "Return structured data only. Identify visible window tags/marks, nearby room labels, "
                        "elevation/location notes, and uncertainty. Do not invent marks that are not legible."
                    ),
                },
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "input_text",
                            "text": self._prompt(request),
                        },
                        {
                            "type": "input_image",
                            "image_url": self._image_data_url(request.image_path),
                            "detail": "high",
                        },
                    ],
                },
            ],
            "text": {
                "format": {
                    "type": "json_schema",
                    "name": "window_plan_reference_extraction",
                    "strict": True,
                    "schema": self._response_schema(),
                }
            },
        }
        response = self._post_response(payload)
        parsed = json.loads(self._response_text(response))
        return self._references_from_payload(parsed, request.page_number)

    def _post_response(self, payload: dict[str, object]) -> dict[str, object]:
        body = json.dumps(payload).encode("utf-8")
        request = urllib.request.Request(
            "https://api.openai.com/v1/responses",
            data=body,
            headers={
                "Authorization": f"Bearer {self.settings.openai.api_key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=90) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            details = exc.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"OpenAI Vision request failed with HTTP {exc.code}: {details}") from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(f"OpenAI Vision request failed: {exc.reason}") from exc

    @staticmethod
    def _prompt(request: VisionExtractionRequest) -> str:
        prompt = (
            f"Task: {request.task}\n"
            f"Page number: {request.page_number}\n\n"
            "Find window tags or marks visible on this drawing page. Return each visible occurrence separately. "
            "Use mark values exactly as shown, normalized only for whitespace and casing. "
            "Use room_hint for nearby room names. Use location_hint for elevation labels, gridlines, exterior side, "
            "or other area context. Include short evidence snippets such as visible labels near the mark. "
            "Set needs_review true when the mark is partly obscured, ambiguous, or low confidence. "
            "Use confidence from 0.0 to 1.0 based on legibility."
        )
        if request.analysis_prompt:
            prompt += f"\n\nAdditional project guidance:\n{request.analysis_prompt}"
        return prompt

    @staticmethod
    def _image_data_url(image_path: Path) -> str:
        mime_type = mimetypes.guess_type(image_path.name)[0] or "image/png"
        encoded = base64.b64encode(image_path.read_bytes()).decode("ascii")
        return f"data:{mime_type};base64,{encoded}"

    @staticmethod
    def _response_schema() -> dict[str, object]:
        return {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "plan_references": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "additionalProperties": False,
                        "properties": {
                            "mark": {"type": "string"},
                            "room_hint": {"type": "string"},
                            "location_hint": {"type": "string"},
                            "reference_type": {
                                "type": "string",
                                "enum": ["window_mark", "window_symbol", "elevation_tag", "uncertain"],
                            },
                            "confidence": {"type": "number"},
                            "evidence": {"type": "array", "items": {"type": "string"}},
                            "needs_review": {"type": "boolean"},
                            "review_reason": {"type": "string"},
                        },
                        "required": [
                            "mark",
                            "room_hint",
                            "location_hint",
                            "reference_type",
                            "confidence",
                            "evidence",
                            "needs_review",
                            "review_reason",
                        ],
                    },
                }
            },
            "required": ["plan_references"],
        }

    @staticmethod
    def _response_text(response: dict[str, object]) -> str:
        output_text = response.get("output_text")
        if isinstance(output_text, str) and output_text.strip():
            return output_text

        for output in response.get("output", []):
            if not isinstance(output, dict):
                continue
            for content in output.get("content", []):
                if isinstance(content, dict) and content.get("type") == "output_text":
                    text = content.get("text")
                    if isinstance(text, str) and text.strip():
                        return text
        raise RuntimeError("OpenAI Vision response did not include output text.")

    @staticmethod
    def _references_from_payload(
        payload: dict[str, object], page_number: int
    ) -> list[VisionWindowReference]:
        references: list[VisionWindowReference] = []
        raw_references = payload.get("plan_references", [])
        if not isinstance(raw_references, list):
            return references

        for item in raw_references:
            if not isinstance(item, dict):
                continue
            mark = normalize_window_mark(str(item.get("mark", "")))
            if not mark:
                continue
            confidence = item.get("confidence", 0.0)
            try:
                confidence_value = max(0.0, min(1.0, float(confidence)))
            except (TypeError, ValueError):
                confidence_value = 0.0
            references.append(
                VisionWindowReference(
                    mark=mark,
                    page_number=page_number,
                    room_hint=str(item.get("room_hint", "")),
                    location_hint=str(item.get("location_hint", "")),
                    reference_type=str(item.get("reference_type", "window_mark")),
                    confidence=confidence_value,
                    evidence=[
                        str(value)
                        for value in item.get("evidence", [])
                        if str(value).strip()
                    ]
                    if isinstance(item.get("evidence", []), list)
                    else [],
                    needs_review=bool(item.get("needs_review", confidence_value < 0.6)),
                    review_reason=str(item.get("review_reason", "")),
                )
            )
        return references
