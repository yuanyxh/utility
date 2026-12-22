#!/usr/bin/env python3
"""Scan Swift sources for dynamic dictionary access and enforce a shrinking allowlist."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATTERNS = {
    "any_dict": re.compile(
        r"\[\s*(?:String|AnyHashable)\s*:\s*(?:Any|AnyObject)\??\s*\]"
    ),
    "dictionary_generic": re.compile(
        r"\bDictionary\s*<\s*(?:String|AnyHashable)\s*,\s*(?:Any|AnyObject)\s*>"
    ),
    "ns_dictionary": re.compile(r"\bNSDictionary\b"),
    "json_serialization": re.compile(r"\bJSONSerialization\b"),
}
SCAN_ROOTS = ("Sources", "Tests")
EXEMPT_PREFIXES = (
    "Sources/Core/GatewayConfigSchema.swift",
    "Sources/Core/GatewayDomainContracts.swift",
    "Sources/Core/GatewayGraphProtocol.swift",
    "Sources/Core/GatewayRuntimeContract.swift",
    "Sources/Core/GatewayMemoryContract.swift",
    "Sources/Gateway/",
)
ALLOWLIST_HEADER = "# Per-file limits for dynamic dictionary access. Only shrink."


def strip_code_noise(text: str) -> str:
    out = list(text)
    size = len(text)

    def blank(start: int, end: int) -> None:
        for index in range(max(0, start), min(size, end)):
            if out[index] != "\n":
                out[index] = " "

    index = 0
    while index < size:
        if text.startswith("//", index):
            end = text.find("\n", index)
            end = size if end == -1 else end
            blank(index, end)
            index = end
            continue
        if text.startswith("/*", index):
            depth = 1
            cursor = index + 2
            while cursor < size and depth:
                if text.startswith("/*", cursor):
                    depth += 1
                    cursor += 2
                elif text.startswith("*/", cursor):
                    depth -= 1
                    cursor += 2
                else:
                    cursor += 1
            blank(index, cursor)
            index = cursor
            continue
        if text[index] == "#":
            cursor = index
            while cursor < size and text[cursor] == "#":
                cursor += 1
            if cursor < size and text[cursor] == '"':
                hashes = cursor - index
                close = '"' + "#" * hashes
                end = text.find(close, cursor + 1)
                end = size if end == -1 else end + len(close)
                blank(index, end)
                index = end
                continue
        if text.startswith('"""', index):
            end = text.find('"""', index + 3)
            end = size if end == -1 else end + 3
            blank(index, end)
            index = end
            continue
        if text[index] == '"':
            cursor = index + 1
            while cursor < size:
                if text[cursor] == "\\":
                    cursor += 2
                    continue
                if text[cursor] == '"':
                    cursor += 1
                    break
                if text[cursor] == "\n":
                    break
                cursor += 1
            blank(index, cursor)
            index = cursor
            continue
        index += 1
    return "".join(out)


def scan_file(path: Path, root: Path) -> dict[str, list[int]]:
    text = strip_code_noise(path.read_text(encoding="utf-8"))
    hits: dict[str, list[int]] = {}
    for name, pattern in PATTERNS.items():
        lines = [
            text.count("\n", 0, match.start()) + 1 for match in pattern.finditer(text)
        ]
        if lines:
            hits[name] = lines
    return hits


def scan(root: Path) -> dict[str, dict[str, list[int]]]:
    found: dict[str, dict[str, list[int]]] = {}
    for directory in SCAN_ROOTS:
        base = root / directory
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            rel = path.relative_to(root).as_posix()
            if any(rel == prefix or rel.startswith(prefix) for prefix in EXEMPT_PREFIXES):
                continue
            hits = scan_file(path, root)
            if hits:
                found[rel] = hits
    return found


def load_allowlist(path: Path) -> dict[str, int]:
    entries: dict[str, int] = {}
    if not path.is_file():
        return entries
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        name, _, count = line.partition("=")
        entries[name.strip()] = int(count.strip())
    return entries


def count_hits(hits: dict[str, list[int]]) -> int:
    return sum(len(lines) for lines in hits.values())


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--update",
        action="store_true",
        help="shrink the allowlist to current counts (refuses additions/increases)",
    )
    args = parser.parse_args()
    allowlist_path = ROOT / "scripts" / "dynamic-access-allowlist.txt"
    found = scan(ROOT)
    if args.update:
        existing = load_allowlist(allowlist_path)
        problems = [
            f"{name}: refusing to add/increase dynamic access ({count_hits(hits)})"
            for name, hits in found.items()
            if existing.get(name) is None or count_hits(hits) > existing[name]
        ]
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
        entries = [
            f"{name}={count}"
            for name, hits in found.items()
            if (count := count_hits(hits)) > 0
        ]
        allowlist_path.write_text(
            "\n".join([ALLOWLIST_HEADER, *entries]) + "\n", encoding="utf-8"
        )
        print(f"wrote {len(entries)} entries to {allowlist_path}")
        return 0
    allowed = load_allowlist(allowlist_path)
    failures: list[str] = []
    total = 0
    for name, hits in found.items():
        count = count_hits(hits)
        total += count
        limit = allowed.get(name)
        if limit is None:
            failures.append(f"{name}: unregistered dynamic access ({count})")
        elif count > limit:
            failures.append(f"{name}: count {count} exceeds allowlist {limit}")
        elif limit > 0 and count < limit:
            print(f"allowlist can shrink: {name} {limit} -> {count}")
    for name in allowed:
        if name not in found:
            failures.append(f"{name}: stale allowlist entry (clean or missing)")
    if total:
        print(f"dynamic access hits: {total} in {len(found)} files")
    else:
        print("dynamic access hits: 0")
    if failures:
        for failure in failures:
            print(failure, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
