#!/usr/bin/env python3
"""Compare the host GatewayEntry constants with entries.json (thin wrapper)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--entries", default=str(checks.ROOT / "Sources" / "Gateway" / "entries.json"))
    args = parser.parse_args()
    path = Path(args.entries)
    if not path.is_file():
        print(f"[entries] error: not found {path}", file=sys.stderr)
        return 1
    try:
        violations = checks.check_entries(path)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[entries] error: {exc}", file=sys.stderr)
        return 1
    for message in violations:
        print(f"[entries] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    count = len(json.loads(path.read_text(encoding="utf-8")).get("entries", {}))
    print(f"[entries] ok ({count} contract entries checked against host)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
