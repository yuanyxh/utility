#!/usr/bin/env python3
"""Compare the host prompt catalog with prompts.json (thin wrapper)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402
import contract_cli  # noqa: E402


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


def _ok_detail(path: Path) -> str:
    contract = json.loads(path.read_text(encoding="utf-8"))
    catalog = checks.PROMPT_CATALOG.read_text(encoding="utf-8")
    groups = len(set(checks.GROUP_RE.findall(catalog)))
    return f"{len(contract.get('prompts', []))} prompts, {groups} groups"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract")
    parser.add_argument("--prompts-dir")
    parser.add_argument("--resources-dir", default=str(checks.RESOURCES))
    args = parser.parse_args()
    contract_path = contract_cli.resolve_contract_path(
        args.contract,
        (
            checks.SIBLING_REPO / "contracts" / "prompts.json",
            checks.ROOT / "Sources" / "Gateway" / "prompts.json",
        ),
    )
    prompts_dir = resolve_prompts_dir(args.prompts_dir, contract_path)
    return contract_cli.run_checker(
        tag="prompts",
        contract=contract_path,
        check=lambda path: checks.check_prompts(
            path, prompts_dir, Path(args.resources_dir)
        ),
        ok=_ok_detail,
        missing="missing contract",
        violations_note=lambda violations: print(
            f"[prompts] {len(violations)} violation(s)", file=sys.stderr
        ),
    )


if __name__ == "__main__":
    sys.exit(main())
