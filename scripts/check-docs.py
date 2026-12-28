#!/usr/bin/env python3
"""Validate human-facing Markdown: links, bilingual mirror, headings, fences and no internal fields."""

from __future__ import annotations

import json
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
CODE_SPAN_RE = re.compile(r"`([^`\n]+)`")
SNAKE_IDENT_RE = re.compile(r"^[a-z][a-z0-9]*(?:_[a-z0-9]+)+$")
FIELD_LIST_TRIGGER_RE = re.compile(
    r"(?:响应|状态|返回)\s*(?:包含|返回|含|给出|输出)"
    r"|(?:response|status)\s+(?:contains|returns|includes|carries|gives)",
    re.IGNORECASE,
)
HUMAN_DOCS = ("README.md", "README.zh.md")
# Public prompt file front-matter keys documented in the prompt guide.
PUBLIC_PROMPT_META_KEYS = {"json_keys", "placeholders"}
CLASSIFIER_CONFIG_IDENTIFIERS = {
    "action_matches",
    "alias_of",
    "all_invocations",
    "allowed_write_prefixes",
    "any_arg_matches",
    "any_invocation",
    "any_option",
    "arg_matches",
    "command_prefix",
    "env_assignments",
    "env_matches",
    "except_option",
    "has_heredoc",
    "has_option",
    "has_parse_warning",
    "has_sensitive_path",
    "max_action_chars",
    "max_tokens",
    "max_transcript_chars",
    "max_transcript_lines",
    "python_heredoc",
    "read_path_matches",
    "relative_program",
    "write_path_matches",
}


def markdown_files() -> list[Path]:
    files = [ROOT / name for name in ENTRY_DOCS]
    for root in MIRROR_ROOTS:
        files.extend(sorted((ROOT / root).rglob("*.md")))
    return [path for path in files if path.is_file()]


def human_markdown_files() -> list[Path]:
    files = [ROOT / name for name in HUMAN_DOCS]
    for root in MIRROR_ROOTS:
        files.extend(sorted((ROOT / root).rglob("*.md")))
    return [path for path in files if path.is_file()]


def _collect_property_names(schema: object, out: set[str]) -> None:
    if not isinstance(schema, dict):
        return
    properties = schema.get("properties")
    if isinstance(properties, dict):
        for name, child in properties.items():
            out.add(str(name))
            _collect_property_names(child, out)
    items = schema.get("items")
    if isinstance(items, dict):
        _collect_property_names(items, out)


def allowed_snake_identifiers() -> set[str]:
    """Identifiers a human doc may show: public tool names/parameters and prompt names."""
    allowed = set(PUBLIC_PROMPT_META_KEYS) | set(CLASSIFIER_CONFIG_IDENTIFIERS)
    tools_path = ROOT / "Sources/Gateway/tools.json"
    if tools_path.is_file():
        tools = json.loads(tools_path.read_text(encoding="utf-8"))
        for tool in tools.get("tools", []) or []:
            if not isinstance(tool, dict):
                continue
            allowed.add(str(tool.get("name", "")))
            _collect_property_names(tool.get("input_schema"), allowed)
    prompts_path = ROOT / "Sources/Gateway/prompts.json"
    if prompts_path.is_file():
        prompts = json.loads(prompts_path.read_text(encoding="utf-8"))
        for prompt in prompts.get("prompts", []) or []:
            if isinstance(prompt, dict):
                allowed.add(str(prompt.get("key", "")))
        groups = prompts.get("groups")
        if isinstance(groups, dict):
            allowed.update(str(key) for key in groups)
        elif isinstance(groups, list):
            for group in groups:
                if isinstance(group, str):
                    allowed.add(group)
                elif isinstance(group, dict):
                    allowed.add(str(group.get("id", "")))
    allowed.discard("")
    return allowed


def check_internal_fields(path: Path, allowed: set[str]) -> list[str]:
    rel = path.relative_to(ROOT).as_posix()
    violations: list[str] = []
    for line_no, line, in_fence in split_lines(path.read_text(encoding="utf-8")):
        if in_fence:
            continue
        tokens = [m.group(1).strip() for m in CODE_SPAN_RE.finditer(line)]
        for token in tokens:
            if SNAKE_IDENT_RE.fullmatch(token) and token not in allowed:
                violations.append(
                    f"{rel}:{line_no}: internal identifier `{token}` in human docs; "
                    "describe user-facing behavior instead (documentation.md DOC-10)"
                )
        if FIELD_LIST_TRIGGER_RE.search(line):
            field_tokens = {t for t in tokens if re.fullmatch(r"[A-Za-z][A-Za-z0-9_.-]*", t)}
            if len(field_tokens) >= 2:
                violations.append(
                    f"{rel}:{line_no}: response/status field list in human docs; "
                    "describe observable results instead (documentation.md DOC-10)"
                )
    return violations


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
    allowed = allowed_snake_identifiers()
    for path in human_markdown_files():
        violations.extend(check_internal_fields(path, allowed))
    for message in violations:
        print(f"[docs] violation: {message}", file=sys.stderr)
    if violations:
        return 1
    print(f"[docs] ok ({len(files)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
