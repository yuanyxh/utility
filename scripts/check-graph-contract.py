#!/usr/bin/env python3
"""Compare the host GraphProtocol with graph.json (thin wrapper)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract", default=str(checks.ROOT / "Sources" / "Gateway" / "graph.json"))
    args = parser.parse_args()
    path = Path(args.contract)
    if not path.is_file():
        print(f"[graph] error: not found {path}", file=sys.stderr)
        return 1
    try:
        problems = checks.check_graph(path)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[graph] error: {exc}", file=sys.stderr)
        return 1
    for message in problems:
        print(f"[graph] violation: {message}", file=sys.stderr)
    if problems:
        return 1
    count = len(json.loads(path.read_text(encoding="utf-8")).get("extensions", {}))
    print(f"[graph] ok ({count} extensions match the contract)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
