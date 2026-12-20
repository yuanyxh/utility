#!/usr/bin/env python3
"""Check the host prompt catalog against the gateway prompts contract."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG_SWIFT = ROOT / "Sources" / "Core" / "PromptCatalog.swift"
RESOURCES = ROOT / "Sources" / "Resources"
DEFAULT_CONTRACT = ROOT / "Sources" / "Gateway" / "prompts.json"
SIBLING_REPO = ROOT.parent / "agent-gateway"
BASELINE = "zh-Hans"
SWIFT_ACRONYMS = {"rss": "RSS", "cli": "CLI"}
SWIFT_NAME_ACRONYMS = {"url": "URL"}
EXPECTED_RUNTIME = {
    "translation": "swift",
    "rss": "swift",
    "memory_summary": "gateway",
    "memory_brain": "gateway",
    "quality": "gateway",
}
GROUP_RE = re.compile(
    r'PromptGroup\(id: "([^"]+)", order: \d+, runtime: \.(\w+)\)'
)
CONTENT_RE = re.compile(r"\A---\r?\n(.*?)\r?\n---\r?\n", re.S)
LIST_RE = re.compile(r"^\[(.*)\]$")
LANG_RE = re.compile(r"^[A-Za-z]{2,3}(?:-[A-Za-z0-9]+)*$")


def swift_accessor(key: str) -> str:
    namespace, name = key.split(".", 1)
    ns = SWIFT_ACRONYMS.get(namespace) or "".join(
        part.capitalize() for part in namespace.split("_")
    )
    parts = name.split("_")
    camel = parts[0] + "".join(
        SWIFT_NAME_ACRONYMS.get(part, part.capitalize()) for part in parts[1:]
    )
    return f"L10n.{ns}.{camel}"


def parse_front_matter(path: Path) -> dict[str, object]:
    match = CONTENT_RE.match(path.read_text(encoding="utf-8"))
    if not match:
        raise ValueError(f"{path}: missing front-matter")
    meta: dict[str, str] = {}
    for line in match.group(1).splitlines():
        trimmed = line.strip()
        if not trimmed or trimmed.startswith("#"):
            continue
        if ":" not in trimmed:
            raise ValueError(f"{path}: bad front-matter line {trimmed!r}")
        k, v = trimmed.split(":", 1)
        meta[k.strip()] = v.strip()
    if meta.get("name") != path.stem:
        raise ValueError(f"{path}: name != {path.stem!r}")
    group = meta.get("group", "").strip()
    if not group:
        raise ValueError(f"{path}: missing group")

    def as_list(raw: str) -> list[str]:
        found = LIST_RE.match(raw.strip())
        if not found:
            return []
        return [
            item.strip().strip("\"'")
            for item in found.group(1).split(",")
            if item.strip().strip("\"'")
        ]

    return {
        "group": group,
        "placeholders": as_list(meta.get("placeholders", "")),
        "json_keys": as_list(meta.get("json_keys", "")),
    }


def resolve_contract(arg: str | None) -> Path:
    if arg:
        return Path(arg)
    for candidate in (
        SIBLING_REPO / "contracts" / "prompts.json",
        DEFAULT_CONTRACT,
    ):
        if candidate.is_file():
            return candidate
    return DEFAULT_CONTRACT


def resolve_prompts_dir(arg: str | None, contract: Path) -> Path:
    if arg:
        return Path(arg)
    if contract.parent.name == "contracts":
        candidate = contract.parent.parent / "src" / "agent_gateway" / "prompts"
        if candidate.is_dir():
            return candidate
    return SIBLING_REPO / "src" / "agent_gateway" / "prompts"


def actual_languages(prompts_dir: Path, key: str) -> list[str]:
    langs = []
    for directory in sorted(prompts_dir.iterdir()):
        if directory.is_dir() and (directory / f"{key}.md").is_file():
            langs.append(directory.name)
    if BASELINE not in langs:
        return langs
    return [BASELINE] + [lang for lang in langs if lang != BASELINE]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract")
    parser.add_argument("--prompts-dir")
    parser.add_argument("--resources-dir", default=str(RESOURCES))
    args = parser.parse_args()

    contract_path = resolve_contract(args.contract)
    prompts_dir = resolve_prompts_dir(args.prompts_dir, contract_path)
    resources = Path(args.resources_dir)
    violations: list[str] = []

    if not contract_path.is_file():
        print(f"[prompts] missing contract: {contract_path}", file=sys.stderr)
        return 1
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    entries = contract.get("prompts")
    if not isinstance(entries, list) or not entries:
        print("[prompts] contract has no prompts list", file=sys.stderr)
        return 1

    catalog_swift = CATALOG_SWIFT.read_text(encoding="utf-8")
    group_runtimes = dict(GROUP_RE.findall(catalog_swift))
    known_groups = set(group_runtimes)
    if not known_groups:
        violations.append("PromptCatalog.swift declares no knownGroups")
    for group, runtime in sorted(group_runtimes.items()):
        expected = EXPECTED_RUNTIME.get(group)
        if expected is None:
            violations.append(f"group {group}: not registered in EXPECTED_RUNTIME")
        elif runtime != expected:
            violations.append(
                f"group {group}: runtime .{runtime} != expected .{expected}"
            )

    other_langs = sorted(
        path.stem
        for path in resources.glob("*.json")
        if path.stem != BASELINE and LANG_RE.match(path.stem)
    )
    lang_maps = {
        BASELINE: json.loads((resources / f"{BASELINE}.json").read_text(encoding="utf-8")),
        **{
            lang: json.loads((resources / f"{lang}.json").read_text(encoding="utf-8"))
            for lang in other_langs
        },
    }

    seen_keys: set[str] = set()
    contract_keys: set[str] = set()
    for entry in entries:
        key = str(entry.get("key", ""))
        group = str(entry.get("group", ""))
        if not key or not group:
            violations.append(f"entry missing key/group: {entry!r}")
            continue
        if key in seen_keys:
            violations.append(f"duplicate prompt key: {key}")
        seen_keys.add(key)
        contract_keys.add(key)
        if group not in known_groups:
            violations.append(f"{key}: group {group!r} not in PromptCatalog knownGroups")
        name_l10n = f"settings.prompt_name_{key}"
        group_l10n = f"settings.prompt_group_{group}"
        for lang, mapping in lang_maps.items():
            if name_l10n not in mapping:
                violations.append(f"{lang}: missing l10n key {name_l10n}")
            if group_l10n not in mapping:
                violations.append(f"{lang}: missing l10n key {group_l10n}")
        accessor = swift_accessor(name_l10n)
        if accessor not in catalog_swift:
            violations.append(f"{key}: {accessor} not referenced in PromptCatalog.swift")
        declared = entry.get("languages", [])
        if not isinstance(declared, list) or not declared or declared[0] != BASELINE:
            violations.append(f"{key}: baseline language must be first in languages")
    for group in sorted(known_groups):
        accessor = swift_accessor(f"settings.prompt_group_{group}")
        if accessor not in catalog_swift:
            violations.append(
                f"group {group}: {accessor} not referenced in PromptCatalog.swift"
            )

    if not prompts_dir.is_dir():
        violations.append(f"prompts dir not found: {prompts_dir}")
    else:
        baseline_dir = prompts_dir / BASELINE
        file_features = (
            {path.stem for path in baseline_dir.glob("*.md")}
            if baseline_dir.is_dir()
            else set()
        )
        missing_files = sorted(contract_keys - file_features)
        extra_files = sorted(file_features - contract_keys)
        if missing_files:
            violations.append(f"contract keys missing files: {missing_files}")
        if extra_files:
            violations.append(f"prompt files not in contract: {extra_files}")
        for entry in entries:
            key = str(entry.get("key", ""))
            group = str(entry.get("group", ""))
            declared_langs = list(entry.get("languages", []))
            found_langs = actual_languages(prompts_dir, key)
            if declared_langs != found_langs:
                violations.append(
                    f"{key}: languages {declared_langs} != files {found_langs}"
                )
            for lang in found_langs:
                path = prompts_dir / lang / f"{key}.md"
                try:
                    meta = parse_front_matter(path)
                except ValueError as exc:
                    violations.append(str(exc))
                    continue
                if meta["group"] != group:
                    violations.append(
                        f"{path}: group {meta['group']!r} != contract {group!r}"
                    )
                if set(meta["placeholders"]) != set(entry.get("placeholders", [])):
                    violations.append(f"{path}: placeholders mismatch contract")
                if set(meta["json_keys"]) != set(entry.get("json_keys", [])):
                    violations.append(f"{path}: json_keys mismatch contract")

    for message in violations:
        print(f"[prompts] violation: {message}", file=sys.stderr)
    if violations:
        print(f"[prompts] {len(violations)} violation(s)", file=sys.stderr)
        return 1
    print(f"[prompts] ok ({len(entries)} prompts, {len(known_groups)} groups)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
