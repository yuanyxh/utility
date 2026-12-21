#!/usr/bin/env python3
"""Compare the host prompt catalog with prompts.json (thin wrapper)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402


def resolve_contract(arg: str | None) -> Path:
    if arg:
        return Path(arg)
    for candidate in (
        checks.SIBLING_REPO / "contracts" / "prompts.json",
        checks.ROOT / "Sources" / "Gateway" / "prompts.json",
    ):
        if candidate.is_file():
            return candidate
    return checks.ROOT / "Sources" / "Gateway" / "prompts.json"


def resolve_prompts_dir(arg: str | None, contract: Path) -> Path:
    if arg:
        return Path(arg)
    if contract.parent.name == "contracts":
        sibling = contract.parent.parent / "src" / "agent_gateway" / "prompts"
        if sibling.is_dir():
            return sibling
    local = contract.parent / "prompts"
    if local.is_dir():
        return local
    return checks.SIBLING_REPO / "src" / "agent_gateway" / "prompts"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract")
    parser.add_argument("--prompts-dir")
    parser.add_argument("--resources-dir", default=str(checks.RESOURCES))
    args = parser.parse_args()
    contract_path = resolve_contract(args.contract)
    prompts_dir = resolve_prompts_dir(args.prompts_dir, contract_path)
    if not contract_path.is_file():
        print(f"[prompts] missing contract: {contract_path}", file=sys.stderr)
        return 1
    try:
        violations = checks.check_prompts(
            contract_path, prompts_dir, Path(args.resources_dir)
        )
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[prompts] error: {exc}", file=sys.stderr)
        return 1
    for message in violations:
        print(f"[prompts] violation: {message}", file=sys.stderr)
    if violations:
        print(f"[prompts] {len(violations)} violation(s)", file=sys.stderr)
        return 1
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    catalog = checks.PROMPT_CATALOG.read_text(encoding="utf-8")
    groups = len(set(checks.GROUP_RE.findall(catalog)))
    print(f"[prompts] ok ({len(contract.get('prompts', []))} prompts, {groups} groups)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
