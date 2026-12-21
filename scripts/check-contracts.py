#!/usr/bin/env python3
"""Validate every gateway contract against host source constants.

Usage:
    python3 scripts/check-contracts.py [--contracts-dir DIR] [--prompts-dir DIR] [--resources-dir DIR]

Resolution defaults: Sources/Gateway, prompts from the sibling gateway repo when
present (development checkout) else Sources/Gateway/prompts.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402


def resolve_contracts_dir(raw: str | None) -> Path:
    if raw:
        return Path(raw)
    local = checks.ROOT / "Sources" / "Gateway"
    if (local / "manifest.json").is_file():
        return local
    sibling = checks.SIBLING_REPO / "contracts"
    if (sibling / "manifest.json").is_file():
        return sibling
    return local


def resolve_prompts_dir(raw: str | None, contracts_dir: Path) -> Path:
    if raw:
        return Path(raw)
    local = contracts_dir / "prompts"
    if local.is_dir():
        return local
    sibling = checks.SIBLING_REPO / "src" / "agent_gateway" / "prompts"
    if sibling.is_dir():
        return sibling
    return local


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contracts-dir")
    parser.add_argument("--prompts-dir")
    parser.add_argument("--resources-dir", default=str(checks.RESOURCES))
    args = parser.parse_args()
    contracts_dir = resolve_contracts_dir(args.contracts_dir)
    prompts_dir = resolve_prompts_dir(args.prompts_dir, contracts_dir)
    return checks.check_all(
        contracts_dir=contracts_dir,
        prompts_dir=prompts_dir,
        resources_dir=Path(args.resources_dir),
    )


if __name__ == "__main__":
    sys.exit(main())
