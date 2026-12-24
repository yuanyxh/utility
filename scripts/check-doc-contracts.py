#!/usr/bin/env python3
"""Check counts and schema versions in managed docs against exported contracts."""

from __future__ import annotations

import ast
import json
import re
import sys
import time
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
CONTRACTS = ROOT / "Sources" / "Gateway"
GEN_CONTRACTS = ROOT / "scripts" / "gen-contracts.py"

MANAGED_DOCS = (
    ".claude/CLAUDE.md",
    "README.md",
    "README.zh.md",
    "AGENTS.md",
    "Sources/Gateway/README.md",
    ".claude/docs/architecture/agent-mesh.md",
    ".claude/docs/architecture/build.md",
    ".claude/docs/architecture/config.md",
    ".claude/docs/architecture/contracts.md",
    ".claude/docs/architecture/llm-and-prompts.md",
    ".claude/docs/architecture/mcp-server.md",
    ".claude/docs/architecture/memory-brain.md",
    ".claude/docs/architecture/overview.md",
    ".claude/docs/architecture/panel-ui.md",
    ".claude/docs/architecture/portability.md",
    ".claude/docs/architecture/project-graph.md",
    ".claude/docs/architecture/python-layout.md",
    ".claude/docs/architecture/python-runtime.md",
    ".claude/docs/architecture/retrieval.md",
    ".claude/docs/architecture/rss.md",
    ".claude/docs/architecture/terminal.md",
    ".claude/docs/architecture/token-proxy.md",
    ".claude/docs/architecture/workspace.md",
)

PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("prompts", re.compile(r"(?P<n>\d+)\s*(?:个提示词|个模板文件|prompts?\b)", re.I)),
    ("groups", re.compile(r"(?P<n>\d+)\s*(?:个分组|groups?\b)", re.I)),
    (
        "contracts",
        re.compile(
            r"(?:契约固定|固定)\s*(?P<a>\d+)\s*个"
            r"|(?P<b>\d+)\s*(?:个契约|份(?:[^，。；\n]{0,16})?契约|contracts?\b)"
            r"|校验\s*(?P<c>\d+)\s*项"
            r"|覆盖\s*(?P<d>\d+)\s*个契约"
            r"|(?:契约数|契约个数)\s*[=：:]?\s*(?P<e>\d+)",
            re.I,
        ),
    ),
    (
        "generators",
        re.compile(
            r"(?P<n>\d+)\s*(?:个生成器|generators?\b)"
            r"|(?:生成器数|生成器个数)\s*[=：:]?\s*(?P<m>\d+)",
            re.I,
        ),
    ),
    (
        "schema",
        re.compile(
            r"memory_graph\.sqlite[^\n]*?v(?P<a>\d+)\s*schema"
            r"|PRAGMA user_version=(?P<b>\d+)"
            r"|schema\s*演进\s*(?:v\d+\s*→\s*)?v(?P<c>\d+)",
            re.I,
        ),
    ),
    ("channels", re.compile(r"(?P<n>\d+)\s*(?:个渠道|channels?\b)", re.I)),
)


def _read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def _generator_count(path: Path) -> int:
    tree = ast.parse(path.read_text(encoding="utf-8"))
    for node in tree.body:
        if isinstance(node, ast.Assign):
            names = [t.id for t in node.targets if isinstance(t, ast.Name)]
            if "GENERATORS" in names:
                value = ast.literal_eval(node.value)
                if not isinstance(value, tuple):
                    raise ValueError("GENERATORS must be a tuple")
                return len(value)
    raise ValueError("GENERATORS not found")


def load_expected(root: Path = ROOT) -> tuple[dict[str, int], list[str]]:
    contracts = root / "Sources" / "Gateway"
    prompts = _read_json(contracts / "prompts.json")
    memory = _read_json(contracts / "memory.json")
    data = _read_json(contracts / "data.json")
    manifest = _read_json(contracts / "manifest.json")
    observability = _read_json(contracts / "observability.json")
    schema = memory.get("memory_schema_version")
    problems: list[str] = []
    if not isinstance(schema, int) or isinstance(schema, bool):
        problems.append("memory.json memory_schema_version invalid")
        schema = 0
    if data.get("schema_version") != schema:
        problems.append("data.json schema_version != memory_schema_version")
    runtime = data.get("migration_runtime", {})
    if runtime.get("sqlite_user_version") != schema:
        problems.append("data.json sqlite_user_version != memory_schema_version")
    metadata = prompts.get("group_metadata", [])
    groups = prompts.get("groups", [])
    if not isinstance(metadata, list) or not metadata:
        problems.append("prompts.json group_metadata missing")
    elif set(groups) != {item.get("id") for item in metadata if isinstance(item, dict)}:
        problems.append("prompts.json groups != group_metadata ids")
    expected = {
        "prompts": len(prompts.get("prompts", [])),
        "groups": len(metadata) if isinstance(metadata, list) else 0,
        "contracts": len(manifest.get("contracts", [])),
        "generators": _generator_count(root / "scripts" / "gen-contracts.py"),
        "schema": schema,
        "channels": len(observability.get("channels", {})),
    }
    return expected, problems


def scan_text(rel_path: str, text: str, expected: dict[str, int]) -> list[str]:
    violations: set[str] = set()
    for line_no, line in enumerate(text.splitlines(), 1):
        for kind, pattern in PATTERNS:
            for match in pattern.finditer(line):
                raw = next(
                    (value for key, value in match.groupdict().items() if value is not None),
                    None,
                )
                if raw is None:
                    continue
                actual = int(raw)
                wanted = expected[kind]
                if actual != wanted:
                    violations.add(
                        f"{rel_path}:{line_no}: {kind} count {actual} != contract {wanted}"
                    )
    return sorted(violations)


def check_docs(
    root: Path = ROOT,
    *,
    expected: dict[str, int] | None = None,
    files: tuple[str, ...] | None = None,
) -> list[str]:
    if expected is None:
        expected, problems = load_expected(root)
    else:
        problems = []
    violations = list(problems)
    targets = MANAGED_DOCS if files is None else files
    for rel in targets:
        path = root / rel
        if not path.is_file():
            violations.append(f"{rel}: missing managed doc")
            continue
        violations.extend(scan_text(rel, path.read_text(encoding="utf-8"), expected))
    return violations


def main() -> int:
    started = time.perf_counter()
    expected, problems = load_expected()
    violations = problems + check_docs(ROOT, expected=expected)
    elapsed_ms = (time.perf_counter() - started) * 1000
    for message in violations:
        print(f"[doc-contracts] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    print(
        f"[doc-contracts] ok ({len(MANAGED_DOCS)} files, "
        f"{len(PATTERNS)} checks, {elapsed_ms:.1f} ms)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
