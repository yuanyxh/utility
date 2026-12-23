"""Shared CLI helpers for contract generators and checkers."""

from __future__ import annotations

import argparse
import json
import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any


def require_contract_version(contract: dict[str, Any], expected: int = 1) -> int:
    version = contract.get("contract_version")
    if not isinstance(version, int) or isinstance(version, bool) or version != expected:
        raise ValueError(f"contract_version missing or != {expected}")
    return version


def resolve_contract_path(
    arg: str | None,
    candidates: tuple[Path, ...],
    *,
    fallback: Path | None = None,
) -> Path:
    if arg:
        return Path(arg)
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return fallback or candidates[-1]


def resolve_directory(
    arg: str | None,
    candidates: tuple[Path, ...],
    *,
    marker: str = "manifest.json",
    fallback: Path | None = None,
) -> Path:
    if arg:
        return Path(arg)
    for candidate in candidates:
        exists = (candidate / marker).is_file() if marker else candidate.is_dir()
        if exists:
            return candidate
    return fallback or candidates[-1]


def generator_args(
    default_output: Path, *, contract_flag: str = "--contract"
) -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument(contract_flag)
    parser.add_argument("--output", default=str(default_output))
    parser.add_argument("--check", action="store_true")
    return parser.parse_args()


def checker_args(
    default_contract: Path, *, contract_flag: str = "--contract"
) -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument(contract_flag, default=str(default_contract))
    return parser.parse_args()


def _finish_generator(
    tag: str,
    output: Path,
    *,
    check: bool,
    ok_detail: str,
    rendered: str,
) -> int:
    if check:
        if not output.is_file():
            print(f"[{tag}] missing generated file: {output}", file=sys.stderr)
            return 1
        if output.read_text(encoding="utf-8") != rendered:
            print(
                f"[{tag}] drift: {output} differs from generator output",
                file=sys.stderr,
            )
            return 1
        print(f"[{tag}] ok ({ok_detail})")
        return 0
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(rendered, encoding="utf-8")
    print(f"[{tag}] generated {output}")
    return 0


def run_generator(
    *,
    tag: str,
    output: Path,
    check: bool,
    ok_detail: str,
    render: Callable[[], str],
) -> int:
    try:
        rendered = render()
    except (OSError, ValueError) as exc:
        print(f"[{tag}] error: {exc}", file=sys.stderr)
        return 1
    return _finish_generator(
        tag, output, check=check, ok_detail=ok_detail, rendered=rendered
    )


def run_json_generator(
    *,
    tag: str,
    contract_path: Path,
    output: Path,
    check: bool,
    source_name: str,
    render: Callable[[dict[str, Any]], str],
) -> int:
    if not contract_path.is_file():
        print(f"[{tag}] missing contract: {contract_path}", file=sys.stderr)
        return 1
    return run_generator(
        tag=tag,
        output=output,
        check=check,
        ok_detail=f"{output.name} matches {source_name}",
        render=lambda: render(json.loads(contract_path.read_text(encoding="utf-8"))),
    )


def run_checker(
    *,
    tag: str,
    contract: Path,
    check: Callable[[Path], list[str]],
    ok: Callable[[Path], str],
    missing: str = "error: not found",
    violations_note: Callable[[list[str]], None] | None = None,
) -> int:
    if not contract.is_file():
        print(f"[{tag}] {missing}: {contract}", file=sys.stderr)
        return 1
    try:
        violations = check(contract)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[{tag}] error: {exc}", file=sys.stderr)
        return 1
    for message in violations:
        print(f"[{tag}] violation: {message}", file=sys.stderr)
    if violations:
        if violations_note is not None:
            violations_note(violations)
        return 1
    print(f"[{tag}] ok ({ok(contract)})")
    return 0
