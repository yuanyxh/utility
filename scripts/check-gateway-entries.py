#!/usr/bin/env python3
"""Compare the host GatewayEntry constants with entries.json (thin wrapper)."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402
import contract_cli  # noqa: E402


def main() -> int:
    args = contract_cli.checker_args(
        checks.ROOT / "Sources" / "Gateway" / "entries.json",
        contract_flag="--entries",
    )
    return contract_cli.run_checker(
        tag="entries",
        contract=Path(args.entries),
        check=checks.check_entries,
        ok=lambda path: (
            f"{len(json.loads(path.read_text(encoding='utf-8')).get('entries', {}))} "
            "contract entries checked against host"
        ),
    )


if __name__ == "__main__":
    sys.exit(main())
