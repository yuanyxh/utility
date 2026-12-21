#!/usr/bin/env python3
"""Validate a generated agent-gateway.yaml payload against config.json schema."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def flatten(value, prefix: str, out: set[str]) -> None:
    if isinstance(value, dict):
        for key, child in value.items():
            path = f"{prefix}.{key}" if prefix else str(key)
            flatten(child, path, out)
        if not value and prefix:
            out.add(prefix)
    elif isinstance(value, list):
        out.add(prefix)
    else:
        out.add(prefix)


def covered(path: str, keys: dict) -> bool:
    if path in keys:
        return True
    for schema_path, entry in keys.items():
        if not isinstance(entry, dict) or entry.get("type") != "object":
            continue
        fields = entry.get("constraints", {}).get("fields")
        if isinstance(fields, dict) and fields:
            if path in {f"{schema_path}.{field}" for field in fields}:
                return True
            continue
        prefix = schema_path + "."
        if (
            path.startswith(prefix)
            and "host" in entry.get("writable_by", [])
            and not any(item.startswith(prefix) for item in keys)
        ):
            return True
    return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--contract",
        default=str(ROOT / "Sources" / "Gateway" / "config.json"),
    )
    parser.add_argument("--generated", required=True)
    args = parser.parse_args()
    contract_path = Path(args.contract)
    generated_path = Path(args.generated)
    if not contract_path.is_file():
        print(f"[config] missing contract: {contract_path}", file=sys.stderr)
        return 1
    if not generated_path.is_file():
        print(f"[config] missing generated config: {generated_path}", file=sys.stderr)
        return 1
    try:
        schema = json.loads(contract_path.read_text(encoding="utf-8"))
        generated = json.loads(generated_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[config] error: {exc}", file=sys.stderr)
        return 1
    keys = schema.get("keys", {})
    paths: set[str] = set()
    flatten(generated, "", paths)
    unknown = sorted(path for path in paths if not covered(path, keys))
    if unknown:
        print(f"[config] {len(unknown)} key(s) not in schema:", file=sys.stderr)
        for path in unknown:
            print(f"[config] violation: {path}", file=sys.stderr)
        return 1
    print(f"[config] ok ({len(paths)} generated keys covered by config.json)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
