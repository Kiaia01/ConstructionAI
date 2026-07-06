from app.services.ocr_provider import NullOCRProvider
from app.services.ocr_provider_factory import create_ocr_provider


def test_unknown_ocr_provider_falls_back_to_null_provider() -> None:
    provider = create_ocr_provider("unknown-provider")

    assert isinstance(provider, NullOCRProvider)
    assert provider.provider_name == "none"
