from app.services.provider_registry import ProviderRegistry


def test_provider_registry_includes_active_embedded_text_provider() -> None:
    providers = ProviderRegistry().list()

    assert any(provider.provider_name == "Embedded PDF Text" and provider.status == "Active" for provider in providers)
