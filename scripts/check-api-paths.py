#!/usr/bin/env python3
"""Check literal gateway REST paths used by Swift exist in api.json."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PATH_RE = re.compile(r'"((?:/api|/mesh|/usage|/open|/raw|/v1|/health)[^"]*)"')
PREFIXES = ("/api/", "/mesh/", "/usage/", "/open/", "/raw/", "/v1/")


def route_matches(path: str, routes: set[str]) -> bool:
    if path in routes:
        return True
    for route in routes:
        if "{" not in route:
            continue
        prefix = route.split("{", 1)[0]
        if prefix and path.startswith(prefix):
            return True
    return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--contract",
        default=str(ROOT / "Sources" / "Gateway" / "api.json"),
    )
    parser.add_argument("--sources", default=str(ROOT / "Sources"))
    args = parser.parse_args()
    contract_path = Path(args.contract)
    if not contract_path.is_file():
        print(f"[api-paths] missing contract: {contract_path}", file=sys.stderr)
        return 1
    payload = json.loads(contract_path.read_text(encoding="utf-8"))
    routes = {str(route.get("path")) for route in payload.get("routes", [])}
    sources = Path(args.sources)
    violations: list[str] = []
    checked = 0
    for path in sorted(sources.rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        for match in PATH_RE.finditer(text):
            value = match.group(1)
            if value.startswith(PREFIXES) or value == "/health":
                checked += 1
                if not route_matches(value, routes):
                    rel = path.relative_to(sources)
                    violations.append(f"{rel}: path {value!r} not in api.json")
    for message in violations:
        print(f"[api-paths] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    print(f"[api-paths] ok ({checked} host path literals in api.json)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
