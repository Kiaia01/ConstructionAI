from __future__ import annotations

import re


WINDOW_MARK = re.compile(r"\bW\d+-\d+\b|\bW-\d+\b|\bW\d+\b", re.IGNORECASE)
DOUBLED_WINDOW_MARK = re.compile(r"W+1+-+(\d{2,})", re.IGNORECASE)


def collapse_repeated_characters(text: str) -> str:
    pieces: list[str] = []
    for char in text:
        if not pieces or pieces[-1] != char:
            pieces.append(char)
    return "".join(pieces)


def normalize_window_mark(raw: str) -> str:
    value = raw.upper().replace(" ", "").strip()
    if not value:
        return ""

    doubled = DOUBLED_WINDOW_MARK.fullmatch(value)
    if doubled:
        digits = doubled.group(1)
        if len(digits) >= 2:
            digits = digits[::2]
        return f"W1-{int(digits):02d}"

    compact = collapse_repeated_characters(value)
    match = re.fullmatch(r"W(\d+)-(\d+)", compact)
    if match:
        return f"W{int(match.group(1))}-{int(match.group(2)):02d}"

    match = re.fullmatch(r"W-(\d+)", compact)
    if match:
        return f"W-{int(match.group(1))}"

    match = re.fullmatch(r"W(\d+)", compact)
    if match:
        return f"W{int(match.group(1))}"

    return compact


def is_window_mark(value: str) -> bool:
    return bool(WINDOW_MARK.fullmatch(normalize_window_mark(value)))
