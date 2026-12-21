#!/usr/bin/env python3
"""Compare the host ArchiveScope with data.json (thin wrapper)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract", default=str(checks.ROOT / "Sources" / "Gateway" / "data.json"))
    args = parser.parse_args()
    path = Path(args.contract)
    if not path.is_file():
        print(f"[data] error: not found {path}", file=sys.stderr)
        return 1
    try:
        problems = checks.check_data(path)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[data] error: {exc}", file=sys.stderr)
        return 1
    for message in problems:
        print(f"[data] violation: {message}", file=sys.stderr)
    if problems:
        return 1
    count = len(json.loads(path.read_text(encoding="utf-8")).get("files", []))
    print(f"[data] ok ({count} gateway data files match ArchiveScope)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
