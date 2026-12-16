"""Central defaults for organization-specific display labels.

This registry affects presentation terminology only. It does not rename database
objects, API resources, or relationships. Persist only tenant overrides.
"""

from __future__ import annotations

from dataclasses import dataclass
from types import MappingProxyType
from typing import Mapping
import unicodedata


@dataclass(frozen=True)
class EntityLabelDefinition:
    entity_type: str
    singular_label: str
    plural_label: str
    customizable: bool


ENTITY_LABEL_REGISTRY: Mapping[str, EntityLabelDefinition] = MappingProxyType(
    {
        label.entity_type: label
        for label in (
            EntityLabelDefinition("accounts", "Account", "Accounts", True),
            EntityLabelDefinition("projects", "Project", "Projects", True),
            EntityLabelDefinition("estimates", "Estimate", "Estimates", True),
            EntityLabelDefinition("proposals", "Proposal", "Proposals", True),
            EntityLabelDefinition("documents", "Document", "Documents", True),
            EntityLabelDefinition("activities", "Activity", "Activities", True),
            EntityLabelDefinition("activity:note", "Note", "Notes", True),
            EntityLabelDefinition("tasks", "Task", "Tasks", True),
            EntityLabelDefinition("contacts", "Contact", "Contacts", False),
            EntityLabelDefinition("employees", "Employee", "Employees", False),
            EntityLabelDefinition("users", "User", "Users", False),
        )
    }
)


def resolve_entity_labels(
    entity_type: str,
    override: Mapping[str, str] | None = None,
) -> EntityLabelDefinition:
    """Return an override when present, otherwise the centralized app default."""
    try:
        definition = ENTITY_LABEL_REGISTRY[entity_type]
    except KeyError as exc:
        raise ValueError(f"Unknown entity label type: {entity_type}") from exc

    if override is None:
        return definition
    if not definition.customizable:
        raise ValueError(f"The {entity_type} label cannot be customized")
    if set(override) - {"singular_label", "plural_label"}:
        raise ValueError("An entity label override can contain only singular_label and plural_label")

    singular = override.get("singular_label", definition.singular_label)
    plural = override.get("plural_label", definition.plural_label)
    return EntityLabelDefinition(
        entity_type=entity_type,
        singular_label=_validate_label(singular, "singular_label"),
        plural_label=_validate_label(plural, "plural_label"),
        customizable=True,
    )


def _validate_label(value: str, field: str) -> str:
    if not isinstance(value, str):
        raise ValueError(f"{field} must be text")
    value = value.strip()
    if not value or len(value) > 64 or any(unicodedata.category(char) == "Cc" for char in value):
        raise ValueError(f"{field} must contain 1 to 64 printable characters")
    return value
