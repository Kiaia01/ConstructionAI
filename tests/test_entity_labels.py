import pytest

from app.entity_labels import ENTITY_LABEL_REGISTRY, resolve_entity_labels


def test_defaults_resolve_without_tenant_override():
    labels = resolve_entity_labels("accounts")
    assert (labels.singular_label, labels.plural_label) == ("Account", "Accounts")


def test_custom_override_resolves_singular_and_plural():
    labels = resolve_entity_labels("accounts", {"singular_label": "Client", "plural_label": "Clients"})
    assert (labels.singular_label, labels.plural_label) == ("Client", "Clients")


def test_partial_override_uses_default_for_unspecified_label():
    labels = resolve_entity_labels("projects", {"plural_label": "Jobs"})
    assert (labels.singular_label, labels.plural_label) == ("Project", "Jobs")


def test_activity_note_is_a_label_identifier_not_a_separate_entity():
    labels = resolve_entity_labels("activity:note")
    assert (labels.singular_label, labels.plural_label) == ("Note", "Notes")
    assert "notes" not in ENTITY_LABEL_REGISTRY


@pytest.mark.parametrize("entity_type", ["contacts", "employees", "users"])
def test_fixed_labels_reject_overrides(entity_type):
    with pytest.raises(ValueError, match="cannot be customized"):
        resolve_entity_labels(entity_type, {"singular_label": "Person"})


def test_unknown_entity_type_is_rejected():
    with pytest.raises(ValueError, match="Unknown entity label type"):
        resolve_entity_labels("arbitrary_entity")


@pytest.mark.parametrize("value", ["", "  ", "x" * 65, "line\nbreak"])
def test_invalid_label_values_are_rejected(value):
    with pytest.raises(ValueError):
        resolve_entity_labels("accounts", {"singular_label": value})


def test_registry_cannot_be_mutated_at_runtime():
    with pytest.raises(TypeError):
        ENTITY_LABEL_REGISTRY["new"] = ENTITY_LABEL_REGISTRY["accounts"]
