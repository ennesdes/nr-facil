#!/usr/bin/env python3
"""Garante que eventos em analytics_service.dart constam em analytics.md."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DART = ROOT / "app/lib/core/services/analytics_service.dart"
SPEC = ROOT / "spec/standards/core/analytics.md"


def event_names_from_dart(text: str) -> set[str]:
    return set(re.findall(r"static const event\w+ = '([a-z0-9_]+)';", text))


def events_section_from_spec(text: str) -> str:
    start = text.find("## Eventos")
    if start < 0:
        return ""
    end = text.find("### User properties", start)
    if end < 0:
        end = len(text)
    return text[start:end]


def event_names_from_spec(text: str) -> set[str]:
    section = events_section_from_spec(text)
    names: set[str] = set()
    for line in section.splitlines():
        if not line.startswith("| `"):
            continue
        if line.startswith("| Evento"):
            continue
        if line.startswith("|--------"):
            continue
        cell = line.split("|", 3)[1].strip()
        cell = cell.strip("`")
        for part in re.split(r"\s*/\s*", cell):
            part = part.strip().strip("`")
            if re.fullmatch(r"[a-z0-9_]+", part):
                names.add(part)
    return names


def main() -> int:
    if not DART.is_file() or not SPEC.is_file():
        print("✗ Arquivos de analytics não encontrados")
        return 1

    dart_text = DART.read_text(encoding="utf-8")
    spec_text = SPEC.read_text(encoding="utf-8")

    dart_events = event_names_from_dart(dart_text)
    spec_events = event_names_from_spec(spec_text)

    missing_in_spec = sorted(dart_events - spec_events)
    extra_in_spec = sorted(spec_events - dart_events)

    if missing_in_spec:
        print("✗ Eventos no Dart ausentes em spec/standards/core/analytics.md:")
        for name in missing_in_spec:
            print(f"  - {name}")

    if extra_in_spec:
        print("✗ Eventos na spec sem constante event* no Dart:")
        for name in extra_in_spec:
            print(f"  - {name}")

    if missing_in_spec or extra_in_spec:
        return 1

    print(f"✓ Catálogo analytics OK ({len(dart_events)} eventos)")
    return 0


if __name__ == "__main__":
    sys.exit(main())