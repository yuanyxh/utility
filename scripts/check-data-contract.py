#!/usr/bin/env python3
"""Assert the host ArchiveScope matches every gateway data file contract entry."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCOPE = os.path.join(ROOT, "Sources", "Core", "Archive", "ArchiveScope.swift")
DEFAULT_CONTRACT = os.path.join(ROOT, "Sources", "Gateway", "data.json")
STRING_LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract", default=DEFAULT_CONTRACT)
    args = parser.parse_args()
    if not os.path.isfile(args.contract):
        print(f"[data] error: not found {args.contract}", file=sys.stderr)
        return 1
    with open(args.contract, encoding="utf-8") as handle:
        contract = json.load(handle)
    with open(SCOPE, encoding="utf-8") as handle:
        literals = set(STRING_LITERAL.findall(handle.read()))
    files = contract.get("files", [])
    missing = [
        item["name"]
        for item in files
        if item.get("archive") and item["name"] not in literals
    ]
    unexpected = [
        item["name"]
        for item in files
        if not item.get("archive") and item["name"] in literals
    ]
    for name in missing:
        print(
            f"[data] violation: archived gateway file {name} missing from ArchiveScope",
            file=sys.stderr,
        )
    for name in unexpected:
        print(
            f"[data] violation: gateway file {name} is not archivable but appears in ArchiveScope",
            file=sys.stderr,
        )
    if missing or unexpected:
        return 1
    print(f"[data] ok ({len(files)} gateway data files match ArchiveScope)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
