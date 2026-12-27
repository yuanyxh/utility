#!/usr/bin/env python3
"""Validate human-facing Markdown: links, bilingual mirror, headings and fences."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

ENTRY_DOCS = (
    "README.md",
    "README.zh.md",
    "AGENTS.md",
    ".claude/CLAUDE.md",
)
MIRROR_ROOTS = (Path("docs/zh"), Path("docs/en"))

LINK_RE = re.compile(r"(?<!!)\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
FENCE_RE = re.compile(r"^(?P<indent>\s*)(?P<fence>`{3,}|~{3,})(?P<info>.*)$")
HEADING_RE = re.compile(r"^#\s+\S")
EXTERNAL_PREFIXES = ("http://", "https://", "mailto:", "tel:")


def markdown_files() -> list[Path]:
    files = [ROOT / name for name in ENTRY_DOCS]
    for root in MIRROR_ROOTS:
        files.extend(sorted((ROOT / root).rglob("*.md")))
    return [path for path in files if path.is_file()]


def split_lines(text: str) -> list[tuple[int, str, bool]]:
    """Return (line_no, line, in_fence) for every line."""
    result: list[tuple[int, str, bool]] = []
    fence_char = ""
    fence_len = 0
    for number, line in enumerate(text.splitlines(), 1):
        match = FENCE_RE.match(line)
        if not fence_char:
            if match:
                fence_char = match.group("fence")[0]
                fence_len = len(match.group("fence"))
            result.append((number, line, bool(match)))
            continue
        result.append((number, line, True))
        if match and match.group("fence")[0] == fence_char and len(match.group("fence")) >= fence_len:
            if not match.group("info").strip():
                fence_char = ""
                fence_len = 0
    return result


def slugs(text: str) -> set[str]:
    found: set[str] = set()
    for _, line, in_fence in split_lines(text):
        if in_fence or not line.startswith("#"):
            continue
        heading = re.sub(r"^#+\s*", "", line).strip().lower()
        heading = heading.replace("`", "")
        slug = re.sub(r"[^\w\s-]", "", heading, flags=re.UNICODE)
        slug = re.sub(r"\s+", "-", slug.strip())
        if slug:
            found.add(slug)
    return found


def check_file(path: Path) -> list[str]:
    rel = path.relative_to(ROOT).as_posix()
    text = path.read_text(encoding="utf-8")
    violations: list[str] = []
    lines = split_lines(text)
    h1 = [number for number, line, in_fence in lines if not in_fence and HEADING_RE.match(line)]
    if len(h1) != 1:
        violations.append(f"{rel}: expected exactly one H1, found {len(h1)}")
    open_fence: tuple[str, int, int] | None = None
    for number, line in enumerate(text.splitlines(), 1):
        match = FENCE_RE.match(line)
        if open_fence is None:
            if match:
                fence = match.group("fence")
                info = match.group("info").strip()
                if not info:
                    violations.append(f"{rel}:{number}: fenced code block missing language")
                open_fence = (fence[0], len(fence), number)
        else:
            char, length, _ = open_fence
            if (
                match
                and match.group("fence")[0] == char
                and len(match.group("fence")) >= length
                and not match.group("info").strip()
            ):
                open_fence = None
    if open_fence is not None:
        violations.append(f"{rel}:{open_fence[2]}: unclosed code fence")
    for line_no, line, in_fence in lines:
        if in_fence:
            continue
        for match in LINK_RE.finditer(line):
            target = match.group(1).strip()
            if not target or target.startswith("#") or target.startswith(EXTERNAL_PREFIXES):
                continue
            path_part, _, fragment = target.partition("#")
            if not path_part:
                continue
            target_path = (path.parent / path_part).resolve()
            if not target_path.is_file():
                violations.append(f"{rel}:{line_no}: broken link {target}")
                continue
            if fragment and target_path.suffix == ".md":
                target_rel = target_path.relative_to(ROOT.resolve()).as_posix()
                target_slugs = slugs(target_path.read_text(encoding="utf-8"))
                if fragment.lower() not in target_slugs:
                    violations.append(
                        f"{rel}:{line_no}: unknown anchor #{fragment} in {target_rel}"
                    )
    return violations


def check_mirror() -> list[str]:
    violations: list[str] = []
    zh_root, en_root = MIRROR_ROOTS
    zh_files = {
        path.relative_to(ROOT / zh_root).as_posix()
        for path in (ROOT / zh_root).rglob("*.md")
    }
    en_files = {
        path.relative_to(ROOT / en_root).as_posix()
        for path in (ROOT / en_root).rglob("*.md")
    }
    for missing in sorted(zh_files - en_files):
        violations.append(f"docs/en: missing mirror for docs/zh/{missing}")
    for missing in sorted(en_files - zh_files):
        violations.append(f"docs/zh: missing mirror for docs/en/{missing}")
    return violations


def check_entry_links() -> list[str]:
    violations: list[str] = []
    checks = (
        ("README.md", "README.zh.md"),
        ("README.md", "docs/en/README.md"),
        ("README.zh.md", "README.md"),
        ("README.zh.md", "docs/zh/README.md"),
    )
    for source, target in checks:
        text = (ROOT / source).read_text(encoding="utf-8")
        if f"({target})" not in text:
            violations.append(f"{source}: missing link to {target}")
    return violations


def check_index_coverage() -> list[str]:
    violations: list[str] = []
    for root in MIRROR_ROOTS:
        index = (ROOT / root / "README.md").read_text(encoding="utf-8")
        for path in sorted((ROOT / root).rglob("*.md")):
            rel = path.relative_to(ROOT / root).as_posix()
            if rel == "README.md":
                continue
            if f"]({rel})" not in index:
                violations.append(f"{root}/README.md: missing entry for {rel}")
    return violations


def main() -> int:
    violations: list[str] = []
    files = markdown_files()
    for path in files:
        violations.extend(check_file(path))
    violations.extend(check_mirror())
    violations.extend(check_entry_links())
    violations.extend(check_index_coverage())
    for message in violations:
        print(f"[docs] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    print(f"[docs] ok ({len(files)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
