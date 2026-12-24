#!/usr/bin/env python3
"""Single registry entry for generated Swift contract constants."""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"
GENERATORS = (
    ("gen-conventions.py", "conventions.json"),
    ("gen-config-schema.py", "config.json"),
    ("gen-runtime-contract.py", "runtime.json"),
    ("gen-graph-protocol.py", "graph-protocol.json"),
    ("gen-tool-catalog.py", "tools.json"),
    ("gen-memory-contract.py", "memory.json"),
    ("gen-domain-contracts.py", None),
    ("gen-prompt-groups.py", "prompts.json"),
)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--contracts-dir")
    args = parser.parse_args()
    failures: list[str] = []
    contracts_dir = Path(args.contracts_dir) if args.contracts_dir else None
    for script_name, contract_name in GENERATORS:
        command = [sys.executable, str(SCRIPTS / script_name)]
        if args.check:
            command.append("--check")
        if contract_name is None:
            if contracts_dir is not None:
                command.extend(["--contracts-dir", str(contracts_dir)])
        elif contracts_dir is not None:
            command.extend(["--contract", str(contracts_dir / contract_name)])
        result = subprocess.run(command, check=False)
        if result.returncode != 0:
            failures.append(script_name)
    for name in failures:
        print(f"[gen-contracts] failed: {name}", file=sys.stderr)
    if failures:
        return 1
    print(f"[gen-contracts] ok ({len(GENERATORS)} generators)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
