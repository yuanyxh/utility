#!/usr/bin/env python3
"""Guard folder-level layering in the single Swift target.

`Sources/Core` holds infrastructure and shared contracts only; AppKit/Cocoa UI
belongs in `Sources/App`, platform adapters in `Sources/Platform`.
"""

from __future__ import annotations

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE = os.path.join(ROOT, "Sources", "Core")
UI_IMPORT = re.compile(
    r"^\s*(?:@preconcurrency\s+)?import\s+"
    r"(?:(?:class|struct|func|var|let|enum|protocol)\s+)?"
    r"(AppKit|Cocoa|SwiftUI|WebKit)\b",
    re.M,
)


def swift_files(root: str):
    for dirpath, _, names in os.walk(root):
        for name in names:
            if name.endswith(".swift"):
                yield os.path.join(dirpath, name)


def main() -> int:
    violations: list[str] = []
    for path in sorted(swift_files(CORE)):
        text = open(path, encoding="utf-8").read()
        for match in UI_IMPORT.finditer(text):
            rel = os.path.relpath(path, ROOT)
            violations.append(f"{rel}: imports UI framework {match.group(1)}")
    for message in violations:
        print(f"[architecture] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    count = len(list(swift_files(CORE)))
    print(f"[architecture] ok ({count} Core files are UI-framework free)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
