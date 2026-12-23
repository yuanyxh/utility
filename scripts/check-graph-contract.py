#!/usr/bin/env python3
"""Compare the host GraphProtocol with graph.json (thin wrapper)."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402
import contract_cli  # noqa: E402


def main() -> int:
    args = contract_cli.checker_args(
        checks.ROOT / "Sources" / "Gateway" / "graph.json"
    )
    return contract_cli.run_checker(
        tag="graph",
        contract=Path(args.contract),
        check=checks.check_graph,
        ok=lambda path: (
            f"{len(json.loads(path.read_text(encoding='utf-8')).get('extensions', {}))} "
            "extensions match the contract"
        ),
    )


if __name__ == "__main__":
    sys.exit(main())
