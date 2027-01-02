#!/usr/bin/env python3
"""Shared cross-repo contract validators for the utility host.

Every consumer check reads gateway-exported JSON under Sources/Gateway (or the
sibling repo during development) and compares it with host source constants.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONSTANTS = ROOT / "Sources" / "Core" / "Constants.swift"
MCP_DIR = ROOT / "Sources" / "MCP"
ARCHIVE_SCOPE = ROOT / "Sources" / "Core" / "Archive" / "ArchiveScope.swift"
GRAPH_PROTOCOL = ROOT / "Sources" / "Core" / "GatewayGraphProtocol.swift"
PROMPT_CATALOG = ROOT / "Sources" / "Core" / "PromptCatalog.swift"
PROMPT_GROUPS_SWIFT = ROOT / "Sources" / "Core" / "PromptGroups.generated.swift"
RESOURCES = ROOT / "Sources" / "Resources"
SIBLING_REPO = ROOT.parent / "agent-gateway"
CONTRACT_VERSION = 1
REQUIRED_CONTRACTS = (
    "env",
    "entries",
    "graph",
    "data",
    "config",
    "conventions",
    "api",
    "tools",
    "graph-protocol",
    "runtime",
    "prompts",
    "memory",
    "proxy",
    "quality",
    "summarize",
    "mesh",
    "observability",
)
HOST_ONLY_ENV = {
    "PYTHONPATH",
    "HTTP_PROXY",
    "HTTPS_PROXY",
    "PATH",
    "HOME",
    "LANG",
    "LC_ALL",
    "LC_CTYPE",
    "TERM",
    "TERM_PROGRAM",
    "COLORTERM",
    "HOMEBREW_NO_AUTO_UPDATE",
    "HF_HUB_DISABLE_TELEMETRY",
    "HF_HUB_DOWNLOAD_TIMEOUT",
    "UTILITY_CURSOR_TRACE",
    "UTILITY_GATEWAY_USE_WHEEL",
    "MESH_GATEWAY_URL",
    "MINO_BRAIN_MCP_PORT",
    "PYTHONDONTWRITEBYTECODE",
}

BASELINE = "zh-Hans"
SWIFT_ACRONYMS = {"rss": "RSS", "cli": "CLI"}
SWIFT_NAME_ACRONYMS = {"url": "URL"}
GROUP_RE = re.compile(
    r'PromptGroup\(id: "([^"]+)", order: (\d+), runtime: \.(\w+)\)'
)
CONTENT_RE = re.compile(r"\A---\r?\n(.*?)\r?\n---\r?\n", re.S)
LIST_RE = re.compile(r"^\[(.*)\]$")
LANG_RE = re.compile(r"^[A-Za-z]{2,3}(?:-[A-Za-z0-9]+)*$")
STRING_LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
ENTRY_RE = re.compile(r'static let (\w+)\s*=\s*"([^"]+)"')
ENGINE_RE = re.compile(r'static let engineVersion = "([^"]+)"')
SCHEMA_RE = re.compile(r'static let schemaVersion = "([^"]+)"')
BLOCK_RE = re.compile(r"languagesByExtension: \[String: String\] = \[(.*?)\n    \]", re.S)
GRAPH_ENTRY_RE = re.compile(r'"([^"]+)":\s*"([^"]+)"')
ENV_LITERAL_RE = re.compile(r'(?:env|overrides)\[\s*"([A-Z][A-Z0-9_]+)"\s*\]')
ENV_KEY_CONST_RE = re.compile(r'static let \w*EnvKey\s*=\s*"([A-Z][A-Z0-9_]+)"')
ENV_DICT_KEY_RE = re.compile(r'^\s*"([A-Z][A-Z0-9_]+)"\s*:', re.M)


def _read_contract(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def validate_contracts_dir(contracts_dir: Path) -> list[str]:
    """Validate manifest coverage and per-file contract_version."""
    problems: list[str] = []
    manifest_path = contracts_dir / "manifest.json"
    json_files = sorted(
        path.name
        for path in contracts_dir.glob("*.json")
        if path.name != "manifest.json"
    )
    versions: dict[str, int] = {}
    for name in json_files:
        try:
            payload = _read_contract(contracts_dir / name)
        except (OSError, json.JSONDecodeError) as exc:
            problems.append(f"{name}: invalid JSON: {exc}")
            continue
        version = payload.get("contract_version")
        if not isinstance(version, int) or isinstance(version, bool):
            problems.append(f"{name}: missing integer contract_version")
            continue
        if version != CONTRACT_VERSION:
            problems.append(
                f"{name}: contract_version {version} != supported {CONTRACT_VERSION}"
            )
        versions[name] = version

    if not manifest_path.is_file():
        problems.append("manifest.json: missing")
        return problems
    try:
        manifest = _read_contract(manifest_path)
    except (OSError, json.JSONDecodeError) as exc:
        problems.append(f"manifest.json: invalid JSON: {exc}")
        return problems
    if manifest.get("contract_version") != CONTRACT_VERSION:
        problems.append(
            f"manifest.json: contract_version {manifest.get('contract_version')!r} "
            f"!= {CONTRACT_VERSION}"
        )
    entries = manifest.get("contracts")
    if not isinstance(entries, list) or not entries:
        problems.append("manifest.json: contracts list missing or empty")
        return problems
    listed_names: set[str] = set()
    listed_files: set[str] = set()
    for entry in entries:
        if not isinstance(entry, dict):
            problems.append(f"manifest.json: invalid contract entry {entry!r}")
            continue
        name = str(entry.get("name") or "")
        file_name = str(entry.get("file") or "")
        if not name or not file_name:
            problems.append(f"manifest.json: entry missing name/file: {entry!r}")
            continue
        if name in listed_names:
            problems.append(f"manifest.json: duplicate contract name {name}")
        listed_names.add(name)
        listed_files.add(file_name)
        target = contracts_dir / file_name
        if not target.is_file():
            problems.append(f"manifest.json: {name} file missing: {file_name}")
            continue
        if file_name in versions and entry.get("contract_version") != versions[file_name]:
            problems.append(
                f"manifest.json: {name} version {entry.get('contract_version')!r} "
                f"!= {file_name} {versions[file_name]}"
            )
    missing_names = sorted(set(REQUIRED_CONTRACTS) - listed_names)
    if missing_names:
        problems.append(f"manifest.json: missing required contracts: {missing_names}")
    unlisted = sorted(set(json_files) - listed_files)
    if unlisted:
        problems.append(f"manifest.json: unlisted contract files: {unlisted}")
    return problems


def check_entries(entries_path: Path, constants_path: Path = CONSTANTS) -> list[str]:
    contract = _read_contract(entries_path).get("entries", {})
    block = re.search(r"enum GatewayEntry \{(.*?)\n\}", constants_path.read_text(encoding="utf-8"), re.S)
    if not block:
        return [f"cannot find `enum GatewayEntry` in {constants_path}"]
    actual = dict(ENTRY_RE.findall(block.group(1)))
    violations: list[str] = []
    for name, module in sorted(actual.items()):
        if name not in contract:
            violations.append(f"GatewayEntry.{name} = {module!r} is not in the contract")
        elif contract[name] != module:
            violations.append(
                f"GatewayEntry.{name} = {module!r} != contract {contract[name]!r}"
            )
    unused = sorted(set(contract) - set(actual))
    if unused:
        print(f"[entries] note: contract also declares {unused} (host does not launch them)")
    return violations


def check_graph(graph_path: Path, protocol_path: Path = GRAPH_PROTOCOL) -> list[str]:
    contract = _read_contract(graph_path)
    source = protocol_path.read_text(encoding="utf-8")
    problems: list[str] = []
    engine = ENGINE_RE.search(source)
    schema = SCHEMA_RE.search(source)
    if not engine or engine.group(1) != contract.get("engine_version"):
        problems.append(
            f"engineVersion {engine.group(1) if engine else 'missing'!r} "
            f"!= {contract.get('engine_version')!r}"
        )
    if not schema or schema.group(1) != contract.get("schema_version"):
        problems.append(
            f"schemaVersion {schema.group(1) if schema else 'missing'!r} "
            f"!= {contract.get('schema_version')!r}"
        )
    block = BLOCK_RE.search(source)
    host_map = dict(GRAPH_ENTRY_RE.findall(block.group(1))) if block else {}
    expected = {
        key.lstrip("."): value for key, value in contract.get("extensions", {}).items()
    }
    if host_map != expected:
        missing = sorted(set(expected) - set(host_map))
        extra = sorted(set(host_map) - set(expected))
        if missing:
            problems.append(f"host missing extensions: {missing}")
        if extra:
            problems.append(f"host has unknown extensions: {extra}")
        for key in sorted(set(host_map) & set(expected)):
            if host_map[key] != expected[key]:
                problems.append(
                    f"extension {key!r}: host {host_map[key]!r} != {expected[key]!r}"
                )
    languages = contract.get("languages")
    if not isinstance(languages, list) or not languages:
        problems.append("languages missing or empty in graph.json")
    else:
        language_set = {str(lang) for lang in languages}
        if len(language_set) != len(languages):
            problems.append("languages contains duplicates in graph.json")
        extension_languages = {str(value) for value in expected.values()}
        if language_set != extension_languages:
            problems.append(
                f"graph.json languages {sorted(language_set)} != extension languages "
                f"{sorted(extension_languages)}"
            )
        protocol_contract = graph_path.parent / "graph-protocol.json"
        if protocol_contract.is_file():
            engine = _read_contract(protocol_contract).get("engine", {})
            protocol_languages = engine.get("languages")
            if not isinstance(protocol_languages, list):
                problems.append("graph-protocol.json engine.languages missing")
            elif {str(lang) for lang in protocol_languages} != language_set:
                problems.append(
                    f"graph.json languages {sorted(language_set)} != graph-protocol "
                    f"engine.languages {sorted(str(lang) for lang in protocol_languages)}"
                )
        builtin_constants = (
            SIBLING_REPO
            / "src"
            / "agent_gateway"
            / "services"
            / "graph"
            / "constants.py"
        )
        if builtin_constants.is_file():
            builtin_languages = _gateway_builtin_languages(builtin_constants)
            if builtin_languages is None:
                problems.append("gateway graph constants EXTENSIONS missing")
            elif builtin_languages != language_set:
                problems.append(
                    f"graph.json languages {sorted(language_set)} != gateway builtin "
                    f"{sorted(builtin_languages)}"
                )
    return problems


def _gateway_builtin_languages(constants_path: Path) -> set[str] | None:
    """Language set of the gateway's built-in graph parsers."""
    import ast

    try:
        tree = ast.parse(constants_path.read_text(encoding="utf-8"))
    except (OSError, SyntaxError):
        return None
    for node in tree.body:
        target_name = None
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name):
                    target_name = target.id
        elif isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name):
            target_name = node.target.id
        if target_name != "EXTENSIONS" or node.value is None:
            continue
        try:
            value = ast.literal_eval(node.value)
        except (SyntaxError, ValueError):
            return None
        if isinstance(value, dict):
            return {str(lang) for lang in value.values()}
        return None
    return None


def check_data(data_path: Path, scope_path: Path = ARCHIVE_SCOPE) -> list[str]:
    contract = _read_contract(data_path)
    files = contract.get("files")
    if not isinstance(files, list) or not files:
        return ["data.json files missing or empty"]
    source = scope_path.read_text(encoding="utf-8")
    literals = set(STRING_LITERAL.findall(source))
    generated = {
        "agent-gateway.yaml": "GatewayConfigWriter.fileName",
        "cold_sync.sqlite": "GatewaySummarizeContract.coldSyncDB",
        "consolidation_state.json": "GatewayDataContract.consolidationState",
        "memory_graph.sqlite": "GatewayDataContract.memoryGraphDB",
        "retrieval_thresholds.json": "GatewayDataContract.retrievalThresholds",
        "snapshots/memory": "GatewayMemoryContract.snapshotDir",
        "summarize_last_run": "GatewaySummarizeContract.lastRunFile",
        "token_usage.sqlite": "GatewayDataContract.tokenUsageDB",
        "tool_output.sqlite": "GatewayDataContract.toolOutputDB",
    }
    problems: list[str] = []
    for item in files:
        name = item["name"]
        ref = generated.get(name)
        if item.get("archive"):
            if ref:
                if ref not in source:
                    problems.append(f"archived gateway file {name} must use {ref} in ArchiveScope")
            elif name not in literals:
                problems.append(f"archived gateway file {name} missing from ArchiveScope")
        elif name in literals and name not in generated:
            problems.append(f"gateway file {name} is not archivable but appears in ArchiveScope")
    return problems


def _swift_accessor(key: str) -> str:
    namespace, name = key.split(".", 1)
    ns = SWIFT_ACRONYMS.get(namespace) or "".join(
        part.capitalize() for part in namespace.split("_")
    )
    parts = name.split("_")
    camel = parts[0] + "".join(
        SWIFT_NAME_ACRONYMS.get(part, part.capitalize()) for part in parts[1:]
    )
    return f"L10n.{ns}.{camel}"


def _parse_front_matter(path: Path) -> dict:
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
    if not meta.get("group", "").strip():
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
        "group": meta["group"].strip(),
        "placeholders": as_list(meta.get("placeholders", "")),
        "json_keys": as_list(meta.get("json_keys", "")),
    }


def _actual_languages(prompts_dir: Path, key: str) -> list[str]:
    langs = []
    for directory in sorted(prompts_dir.iterdir()):
        if directory.is_dir() and (directory / f"{key}.md").is_file():
            langs.append(directory.name)
    if BASELINE not in langs:
        return langs
    return [BASELINE] + [lang for lang in langs if lang != BASELINE]


def check_prompts(
    contract_path: Path,
    prompts_dir: Path,
    resources_dir: Path = RESOURCES,
    catalog_path: Path = PROMPT_CATALOG,
    groups_path: Path = PROMPT_GROUPS_SWIFT,
) -> list[str]:
    violations: list[str] = []
    contract = _read_contract(contract_path)
    entries = contract.get("prompts")
    if not isinstance(entries, list) or not entries:
        return ["contract has no prompts list"]
    catalog_swift = catalog_path.read_text(encoding="utf-8")
    metadata = contract.get("group_metadata")
    expected_groups: dict[str, tuple[int, str]] = {}
    if not isinstance(metadata, list) or not metadata:
        violations.append("contract group_metadata missing or empty")
    else:
        for item in metadata:
            if not isinstance(item, dict):
                violations.append(f"group_metadata item invalid: {item!r}")
                continue
            group_id = item.get("id")
            order = item.get("order")
            runtime = item.get("runtime")
            if not isinstance(group_id, str) or not group_id:
                violations.append(f"group_metadata id invalid: {item!r}")
                continue
            if group_id in expected_groups:
                violations.append(f"duplicate group_metadata id: {group_id}")
                continue
            if not isinstance(order, int) or isinstance(order, bool):
                violations.append(f"group {group_id}: order must be integer")
                continue
            if runtime not in ("swift", "gateway"):
                violations.append(f"group {group_id}: runtime invalid {runtime!r}")
                continue
            expected_groups[group_id] = (order, runtime)
    declared_groups = contract.get("groups")
    if not isinstance(declared_groups, list):
        violations.append("contract groups missing or not list")
    elif set(declared_groups) != set(expected_groups):
        violations.append("contract groups != group_metadata ids")
    if "PromptGroupsGenerated.groups" not in catalog_swift:
        violations.append(
            "PromptCatalog.swift knownGroups must reference PromptGroups.generated.swift"
        )
    generated_groups: dict[str, tuple[int, str]] = {}
    if not groups_path.is_file():
        violations.append(f"missing generated groups: {groups_path}")
    else:
        for line_no, line in enumerate(
            groups_path.read_text(encoding="utf-8").splitlines(), 1
        ):
            if "PromptGroup(" not in line:
                continue
            match = re.fullmatch(
                r'\s*PromptGroup\(id: "([^"]+)", order: (\d+), runtime: \.(\w+)\),\s*',
                line,
            )
            if not match:
                violations.append(
                    f"{groups_path.name}:{line_no}: malformed PromptGroup declaration"
                )
                continue
            group_id, order, runtime = match.groups()
            if group_id in generated_groups:
                violations.append(
                    f"{groups_path.name}:{line_no}: duplicate group {group_id}"
                )
                continue
            generated_groups[group_id] = (int(order), runtime)
    if expected_groups and set(generated_groups) != set(expected_groups):
        violations.append(
            f"PromptGroups.generated.swift groups {sorted(generated_groups)} "
            f"!= contract {sorted(expected_groups)}"
        )
    for group_id, expected in sorted(expected_groups.items()):
        actual = generated_groups.get(group_id)
        if actual is None:
            continue
        if actual != expected:
            violations.append(
                f"group {group_id}: order/runtime {actual} != contract {expected}"
            )
    known_groups = set(expected_groups)
    other_langs = sorted(
        path.stem
        for path in resources_dir.glob("*.json")
        if path.stem != BASELINE and LANG_RE.match(path.stem)
    )
    lang_maps = {
        BASELINE: json.loads((resources_dir / f"{BASELINE}.json").read_text(encoding="utf-8")),
        **{
            lang: json.loads((resources_dir / f"{lang}.json").read_text(encoding="utf-8"))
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
        accessor = _swift_accessor(name_l10n)
        if accessor not in catalog_swift:
            violations.append(f"{key}: {accessor} not referenced in PromptCatalog.swift")
        declared = entry.get("languages", [])
        if not isinstance(declared, list) or not declared or declared[0] != BASELINE:
            violations.append(f"{key}: baseline language must be first in languages")
    for group in sorted(known_groups):
        accessor = _swift_accessor(f"settings.prompt_group_{group}")
        if accessor not in catalog_swift:
            violations.append(
                f"group {group}: {accessor} not referenced in PromptCatalog.swift"
            )
    baseline = str(contract.get("baseline_language", ""))
    if baseline != BASELINE:
        violations.append(f"prompts baseline_language {baseline!r} != {BASELINE!r}")
    loader = contract.get("loader", {})
    if not isinstance(loader, dict) or loader.get("fallback_language") != baseline:
        violations.append("prompts loader.fallback_language mismatch baseline")
    llm = contract.get("llm", {})
    folding = llm.get("system_prompt_folding", {}) if isinstance(llm, dict) else {}
    if folding.get("system_prompts_delimiter") != "---system_prompts":
        violations.append("prompts llm system_prompts_delimiter mismatch")
    if folding.get("content_delimiter") != "---content":
        violations.append("prompts llm content_delimiter mismatch")
    locales = contract.get("locales", {})
    if baseline not in locales.get("available_languages", []):
        violations.append("prompts locales missing baseline language")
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
            found_langs = _actual_languages(prompts_dir, key)
            if declared_langs != found_langs:
                violations.append(
                    f"{key}: languages {declared_langs} != files {found_langs}"
                )
            for lang in found_langs:
                path = prompts_dir / lang / f"{key}.md"
                try:
                    meta = _parse_front_matter(path)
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
                expected_hashes = entry.get("file_sha256", {})
                expected_hash = expected_hashes.get(lang) if isinstance(expected_hashes, dict) else None
                if not expected_hash:
                    violations.append(f"{path}: missing file_sha256 in contract")
                else:
                    import hashlib

                    actual = hashlib.sha256(path.read_bytes()).hexdigest()
                    if actual != expected_hash:
                        violations.append(f"{path}: sha256 differs from contract")
    return violations


def _host_env_names() -> set[str]:
    constants = CONSTANTS.read_text(encoding="utf-8")
    block = re.search(r"enum EnvKeys \{(.*?)\n\}", constants, re.S)
    names = {value for _, value in ENTRY_RE.findall(block.group(1))} if block else set()
    generated_map: dict[str, str] = {}
    for path in (ROOT / "Sources" / "Core").glob("Gateway*Contract*.swift"):
        for prop, value in re.findall(r'public static let (\w+) = "([A-Z][A-Z0-9_]+)"', path.read_text(encoding="utf-8")):
            generated_map[prop] = value
    injected_literal = re.compile(r'(?:env|overrides|environment)\[\s*"([A-Z][A-Z0-9_]+)"\s*\]\s*=')
    injected_ref = re.compile(r'(?:env|overrides|environment)\[\s*(?:[A-Za-z0-9_]+\.)?(\w+)\s*\]\s*=')
    targets = list(MCP_DIR.glob("*.swift")) + [
        ROOT / "Sources" / "App" / "Setup" / "SetupInstaller.swift",
        ROOT / "Sources" / "Core" / "Archive" / "MemorySnapshot.swift",
    ]
    for path in targets:
        if not path.is_file():
            continue
        source = path.read_text(encoding="utf-8")
        names.update(injected_literal.findall(source))
        for ref in injected_ref.findall(source):
            if ref in generated_map:
                names.add(generated_map[ref])
        names.update(ENV_KEY_CONST_RE.findall(source))
        names.update(ENV_DICT_KEY_RE.findall(source))
    return {name for name in names if name not in HOST_ONLY_ENV}


def check_env(env_path: Path) -> list[str]:
    contract = _read_contract(env_path)
    gateway_env = contract.get("env")
    if not isinstance(gateway_env, list) or not gateway_env:
        return ["contract has no env list"]
    gateway_set = {str(name) for name in gateway_env}
    host_set = _host_env_names()
    problems = [
        f"host injects {name} but gateway contract does not declare it"
        for name in sorted(host_set - gateway_set)
    ]
    unused = sorted(gateway_set - host_set)
    if unused:
        print(f"[env] note: {len(unused)} gateway env keys are optional/system (not injected by host)")
    return problems


def check_config(config_path: Path) -> list[str]:
    payload = _read_contract(config_path)
    problems: list[str] = []
    keys = payload.get("keys")
    owners = payload.get("owners")
    if not isinstance(keys, dict) or not keys:
        return ["config schema keys missing or empty"]
    if not isinstance(owners, dict) or not owners:
        problems.append("config schema owners missing")
    env_path = config_path.parent / "env.json"
    declared_env: set[str] = set()
    if env_path.is_file():
        env_payload = _read_contract(env_path)
        declared_env = {str(name) for name in env_payload.get("env", [])}
    if payload.get("key_count") != len(keys):
        problems.append(
            f"key_count {payload.get('key_count')!r} != {len(keys)} keys"
        )
    config_file = payload.get("config_file")
    if not isinstance(config_file, str) or not config_file or "/" in config_file:
        problems.append("config_file missing or invalid")
    config_env = payload.get("env_file")
    if not isinstance(config_env, str) or not config_env:
        problems.append("env_file missing")
    elif declared_env and config_env not in declared_env:
        problems.append(f"env_file {config_env!r} not in env.json")
    for path, entry in keys.items():
        if not isinstance(entry, dict):
            problems.append(f"{path}: invalid schema entry")
            continue
        if entry.get("path") != path:
            problems.append(f"{path}: entry path {entry.get('path')!r} mismatch")
        owner = entry.get("owner")
        if isinstance(owners, dict) and owner not in owners:
            problems.append(f"{path}: unknown owner {owner!r}")
        for field in ("type", "default", "writable_by"):
            if field not in entry:
                problems.append(f"{path}: missing {field}")
        if entry.get("type") not in {
            "string",
            "integer",
            "number",
            "boolean",
            "array",
            "object",
        }:
            problems.append(f"{path}: unknown type {entry.get('type')!r}")
        serialization = entry.get("env_serialization")
        if serialization not in {None, "text", "json", "csv"}:
            problems.append(f"{path}: unknown env_serialization {serialization!r}")
        writable = entry.get("writable_by")
        if not isinstance(writable, list) or not writable:
            problems.append(f"{path}: writable_by must be a non-empty list")
        env_name = entry.get("env")
        if env_name is not None and declared_env and env_name not in declared_env:
            problems.append(f"{path}: env {env_name!r} not in env.json")
    search_keys = payload.get("search_keys", [])
    if not isinstance(search_keys, list) or not any(
        str(key).startswith("search.runtime") for key in search_keys
    ):
        problems.append("search_keys must cover search.runtime.*")
    return problems


def _registered_error_codes(conventions_path: Path) -> set[str]:
    payload = _read_contract(conventions_path)
    codes: set[str] = set()
    for namespace_codes in payload.get("errors", {}).get("namespaces", {}).values():
        if isinstance(namespace_codes, dict):
            codes.update(namespace_codes)
    return codes


def check_api(api_path: Path, conventions_path: Path) -> list[str]:
    payload = _read_contract(api_path)
    problems: list[str] = []
    routes = payload.get("routes")
    if not isinstance(routes, list) or not routes:
        return ["api.json routes missing or empty"]
    if payload.get("route_count") != len(routes):
        problems.append(f"route_count {payload.get('route_count')!r} != {len(routes)} routes")
    paths: set[str] = set()
    codes = _registered_error_codes(conventions_path)
    for route in routes:
        path = str(route.get("path", ""))
        paths.add(path)
        if not path.startswith("/"):
            problems.append(f"invalid route path {path!r}")
        if not route.get("methods"):
            problems.append(f"{path}: missing methods")
        for code in route.get("error_codes", []):
            if code not in codes:
                problems.append(f"{path}: error code {code!r} not registered in conventions")
        response = route.get("response", {})
        if not isinstance(response, dict) or not response.get("format"):
            problems.append(f"{path}: response format missing")
        elif response.get("format") == "json" and not any(
            key in response
            for key in (
                "fields",
                "success_fields",
                "failure_fields",
                "error_fields",
                "get_fields",
                "post_fields",
            )
        ):
            problems.append(f"{path}: response shape missing")
    required_paths = (
        "/health",
        "/mesh/register",
        "/mesh/deregister",
        "/mesh/send",
        "/mesh/heartbeat",
        "/mesh/services",
        "/mesh/health",
        "/api/memories/recent",
        "/api/quality/score",
        "/api/read",
        "/api/llm/chat",
        "/usage/summary",
        "/v1/{path:.*}",
        "/api/memory/snapshot/export",
        "/api/memory/snapshot/restore",
        "/api/memory/schedules",
    )
    missing = [path for path in required_paths if path not in paths]
    if missing:
        problems.append(f"api.json missing host-consumed routes: {missing}")
    return problems


def check_tools(tools_path: Path, config_path: Path | None = None) -> list[str]:
    payload = _read_contract(tools_path)
    problems: list[str] = []
    tools = payload.get("tools")
    if not isinstance(tools, list) or not tools:
        return ["tools.json tools missing or empty"]
    if payload.get("tool_count") != len(tools):
        problems.append(f"tool_count {payload.get('tool_count')!r} != {len(tools)} tools")
    by_name = {str(tool.get("name")): tool for tool in tools if isinstance(tool, dict)}
    table = payload.get("arg_defaults", {}).get("table", {})
    if not isinstance(table, dict) or not table:
        problems.append("arg_defaults.table missing or empty")
    else:
        for tool_name, args in table.items():
            tool = by_name.get(tool_name)
            if tool is None:
                problems.append(f"arg_defaults references unknown tool {tool_name!r}")
                continue
            properties = tool.get("input_schema", {}).get("properties", {})
            for arg, value in args.items():
                if arg not in properties:
                    problems.append(f"{tool_name}.{arg}: default arg not in input_schema")
                elif properties[arg].get("default") != value:
                    problems.append(f"{tool_name}.{arg}: arg_defaults value != input_schema.default")
        if config_path is not None and config_path.is_file():
            contract = _read_contract(config_path)
            config_key = payload.get("arg_defaults", {}).get("config_key")
            if config_key and config_key not in contract.get("keys", {}):
                problems.append(f"arg_defaults.config_key {config_key!r} not in config.json")
    return problems


def check_graph_protocol(protocol_path: Path, graph_path: Path) -> list[str]:
    payload = _read_contract(protocol_path)
    graph = _read_contract(graph_path)
    problems: list[str] = []
    engine = payload.get("engine", {})
    if engine.get("version") != graph.get("engine_version"):
        problems.append(
            f"engine.version {engine.get('version')!r} != graph {graph.get('engine_version')!r}"
        )
    if engine.get("schema_version") != graph.get("schema_version"):
        problems.append(
            f"engine.schema_version {engine.get('schema_version')!r} != graph {graph.get('schema_version')!r}"
        )
    extensions = engine.get("extensions", {})
    expected = {key.lstrip("."): value for key, value in graph.get("extensions", {}).items()}
    actual = {str(key).lstrip("."): value for key, value in extensions.items()}
    if actual != expected:
        problems.append("engine.extensions mismatch graph.json extensions")
    state = payload.get("state_dir", {})
    if state.get("default") != ".agent-gateway":
        problems.append("state_dir.default must be '.agent-gateway'")
    expected_tenant = "<tenant_root>/projects/<sha256(realpath(project_root))[:16]>"
    if state.get("tenant_default") != expected_tenant:
        problems.append(f"state_dir.tenant_default must be {expected_tenant!r}")
    if not payload.get("reason_codes"):
        problems.append("reason_codes missing or empty")
    return problems


def check_runtime(runtime_path: Path, conventions_path: Path) -> list[str]:
    payload = _read_contract(runtime_path)
    env_path = runtime_path.parent / "env.json"
    declared_env = set(_read_contract(env_path).get("env", [])) if env_path.is_file() else set()
    problems: list[str] = []
    services = payload.get("services", {})
    for name in ("gatewayEdge", "proxy"):
        service = services.get(name)
        if not isinstance(service, dict):
            problems.append(f"runtime.json missing service {name!r}")
            continue
        port = service.get("port", {}).get("launcher_base_port")
        if not isinstance(port, int) or port <= 0:
            problems.append(f"runtime.json {name} launcher_base_port invalid")
    for name in ("memoryWorker", "schedulerWorker"):
        service = services.get(name)
        if not isinstance(service, dict):
            problems.append(f"runtime.json missing service {name!r}")
            continue
        if service.get("transport") != "uds":
            problems.append(f"runtime.json {name}.transport must be 'uds'")
        socket = service.get("socket", {})
        if not socket.get("relative_path"):
            problems.append(f"runtime.json {name}.socket.relative_path missing")
        if not service.get("ready_signals", {}).get("values"):
            problems.append(f"runtime.json {name}.ready_signals missing")
    health = payload.get("health", {})
    if health.get("status_ok") != "ok":
        problems.append("health.status_ok must be 'ok'")
    conventions = _read_contract(conventions_path)
    if "ok" not in conventions.get("health", {}).get("statuses", []):
        problems.append("conventions health.statuses missing 'ok'")
    state_fields = payload.get("runtime_state", {}).get("fields", {})
    for field in ("service", "port", "pid", "startedAt"):
        if field not in state_fields:
            problems.append(f"runtime_state missing field {field!r}")
    paths = payload.get("paths", {})
    for key in ("gateway_home", "gateway_cache", "config_file"):
        if not paths.get(key, {}).get("env"):
            problems.append(f"runtime.json paths.{key}.env missing")
    tenant = payload.get("tenant", {})
    for key in ("id_env", "root_env", "user_env"):
        env_name = tenant.get(key)
        if not env_name:
            problems.append(f"runtime.json tenant.{key} missing")
        elif declared_env and env_name not in declared_env:
            problems.append(f"runtime.json tenant.{key} {env_name!r} not in env.json")
    for name in ("gatewayEdge", "proxy"):
        env_name = services.get(name, {}).get("port", {}).get("env")
        if not env_name:
            problems.append(f"runtime.json services.{name}.port.env missing")
        elif declared_env and env_name not in declared_env:
            problems.append(f"runtime.json services.{name}.port.env {env_name!r} not in env.json")
    for key in ("gateway_home", "gateway_cache", "config_file"):
        env_name = paths.get(key, {}).get("env")
        if declared_env and env_name and env_name not in declared_env:
            problems.append(f"runtime.json paths.{key}.env {env_name!r} not in env.json")
    config_path = runtime_path.parent / "config.json"
    if config_path.is_file():
        config = _read_contract(config_path)
        config_file = config.get("config_file")
        config_env = config.get("env_file")
        runtime_config = paths.get("config_file", {})
        if config_env and runtime_config.get("env") != config_env:
            problems.append("runtime.json paths.config_file.env != config.json env_file")
        home_env = paths.get("gateway_home", {}).get("env")
        expected_default = f"<{home_env}>/{config_file}" if home_env and config_file else ""
        if expected_default and runtime_config.get("default") != expected_default:
            problems.append("runtime.json paths.config_file.default mismatch")
    return problems


def check_conventions(conventions_path: Path) -> list[str]:
    payload = _read_contract(conventions_path)
    problems: list[str] = []
    required_sections = (
        "naming",
        "version_negotiation",
        "time",
        "ids",
        "errors",
        "response_envelopes",
        "pagination",
        "config",
        "persistence",
        "logging",
        "health",
        "security",
        "domain_statuses",
    )
    missing = [name for name in required_sections if name not in payload]
    if missing:
        return [f"missing conventions sections: {missing}"]
    version = payload["version_negotiation"].get("contract_version")
    if version != CONTRACT_VERSION:
        problems.append(
            f"version_negotiation.contract_version {version!r} != {CONTRACT_VERSION}"
        )
    namespaces = payload["errors"].get("namespaces")
    if not isinstance(namespaces, dict) or not namespaces:
        problems.append("errors.namespaces missing or empty")
    else:
        for namespace, codes in namespaces.items():
            if not isinstance(codes, dict) or not codes:
                problems.append(f"errors.namespaces.{namespace} empty")
                continue
            for code, spec in codes.items():
                status = spec.get("http_status") if isinstance(spec, dict) else None
                if status is not None and (
                    not isinstance(status, int)
                    or isinstance(status, bool)
                    or not 100 <= status <= 599
                ):
                    problems.append(
                        f"errors.namespaces.{namespace}.{code}: invalid http_status {status!r}"
                    )
    health = payload["health"]
    if health.get("status_field") != "status":
        problems.append("health.status_field must be 'status'")
    if "ok" not in health.get("statuses", []):
        problems.append("health.statuses must include 'ok'")
    patterns = [("time.pattern", payload["time"].get("pattern"))]
    for key, spec in payload["ids"].items():
        if isinstance(spec, dict) and "pattern" in spec:
            patterns.append((f"ids.{key}.pattern", spec["pattern"]))
    for label, pattern in patterns:
        if not isinstance(pattern, str) or not pattern:
            problems.append(f"{label} missing")
            continue
        try:
            re.compile(pattern)
        except re.error as exc:
            problems.append(f"{label}: invalid regex: {exc}")
    validation = payload["pagination"].get("validation", {})
    if not isinstance(validation.get("min_limit"), int) or validation["min_limit"] < 1:
        problems.append("pagination.validation.min_limit must be >= 1")
    if not isinstance(validation.get("min_offset"), int) or validation["min_offset"] < 0:
        problems.append("pagination.validation.min_offset must be >= 0")
    priority = payload["config"].get("priority")
    if not isinstance(priority, list) or not priority:
        problems.append("config.priority missing or empty")
    config_path = conventions_path.parent / "config.json"
    config_file_spec = payload["config"].get("file", {})
    if config_path.is_file():
        config_contract = _read_contract(config_path)
        if config_file_spec.get("override_env") != config_contract.get("env_file"):
            problems.append("conventions config.file.override_env != config.json env_file")
        runtime_path = conventions_path.parent / "runtime.json"
        home_key = ""
        if runtime_path.is_file():
            runtime = _read_contract(runtime_path)
            home_key = runtime.get("paths", {}).get("gateway_home", {}).get("env", "")
        expected_default = (
            f"<{home_key}>/{config_contract.get('config_file')}" if home_key else ""
        )
        if expected_default and config_file_spec.get("default") != expected_default:
            problems.append("conventions config.file.default mismatch")
    hosts = payload["security"].get("loopback_hosts")
    if not isinstance(hosts, list) or "127.0.0.1" not in hosts:
        problems.append("security.loopback_hosts must include 127.0.0.1")
    statuses = payload["domain_statuses"]
    if not isinstance(statuses, dict) or not statuses:
        problems.append("domain_statuses missing or empty")
    else:
        for group, values in statuses.items():
            if not isinstance(values, list) or not values:
                problems.append(f"domain_statuses.{group} empty")
    return problems


def check_memory(memory_path: Path, data_path: Path, conventions_path: Path) -> list[str]:
    payload = _read_contract(memory_path)
    data = _read_contract(data_path)
    codes = _registered_error_codes(conventions_path)
    problems: list[str] = []
    snapshot = payload.get("snapshot", {})
    data_snapshot = data.get("snapshots", {})
    if not snapshot or not data_snapshot:
        return ["memory/data snapshot section missing"]
    for key in ("schema", "schema_version"):
        if snapshot.get(key) != data_snapshot.get(key):
            problems.append(f"memory snapshot.{key} != data.snapshots.{key}")
    if snapshot.get("archive_relative_dir") != data_snapshot.get("relative_dir"):
        problems.append("memory snapshot.archive_relative_dir != data.snapshots.relative_dir")
    if snapshot.get("schema") != "agent-gateway/memory-snapshot/v1":
        problems.append("snapshot schema must be agent-gateway/memory-snapshot/v1")
    if payload.get("archive_snapshot_relative_dir") != snapshot.get("archive_relative_dir"):
        problems.append("memory archive_snapshot_relative_dir mismatch snapshot")
    for code in snapshot.get("error_codes", []):
        if code not in codes:
            problems.append(f"memory error code {code!r} not registered in conventions")
    generated = ROOT / "Sources" / "Core" / "GatewayMemoryContract.swift"
    if generated.is_file():
        source = generated.read_text(encoding="utf-8")
        for key, token in (
            ("archive_relative_dir", "snapshotDir"),
            ("schema", "snapshotSchema"),
        ):
            value = snapshot.get(key)
            if isinstance(value, str) and f'"{value}"' not in source:
                problems.append(f"GatewayMemoryContract missing {token} = {value!r}")
    required = set(snapshot.get("manifest_required_fields", []))
    if not {"schema", "status", "embedder", "collections", "point_count", "shard_count"} <= required:
        problems.append("snapshot manifest_required_fields incomplete")
    if not payload.get("embedder", {}).get("default", {}).get("model"):
        problems.append("memory embedder default missing")
    return problems


def check_proxy(
    proxy_path: Path,
    conventions_path: Path,
    config_path: Path,
    runtime_path: Path,
) -> list[str]:
    payload = _read_contract(proxy_path)
    conventions = _read_contract(conventions_path)
    config = _read_contract(config_path)
    runtime = _read_contract(runtime_path)
    problems: list[str] = []
    entry = payload.get("entry", {})
    proxy_runtime = runtime.get("services", {}).get("proxy", {})
    if entry.get("port_env") != proxy_runtime.get("port", {}).get("env"):
        problems.append("proxy entry.port_env != runtime proxy port.env")
    if entry.get("port_config_key") != proxy_runtime.get("port", {}).get("config_key"):
        problems.append("proxy entry.port_config_key != runtime proxy config_key")
    routes = {str(r.get("path")) for r in payload.get("routes", []) if isinstance(r, dict)}
    for path in ("/health", "/usage/summary", "/usage/tools", "/usage/layers", "/v1/{path:.*}"):
        if path not in routes:
            problems.append(f"proxy routes missing {path}")
    proxy_codes = set(conventions.get("errors", {}).get("namespaces", {}).get("proxy", {}))
    for code in payload.get("conventions", {}).get("error_codes", []):
        if code not in proxy_codes:
            problems.append(f"proxy error code {code!r} not registered")
    keys = config.get("keys", {})
    for path in payload.get("provider_schema", {}).get("config_keys", {}):
        if path not in keys:
            problems.append(f"proxy config key {path!r} missing in config.json")
    for route in payload.get("routes", []):
        if route.get("path") == "/usage/summary":
            fields = set(route.get("response", {}).get("fields", {}))
            for field in ("input_tokens", "output_tokens", "cache_read_tokens", "total_requests", "invalid_requests"):
                if field not in fields:
                    problems.append(f"proxy /usage/summary missing {field}")
    return problems


def check_quality(quality_path: Path, conventions_path: Path, config_path: Path) -> list[str]:
    payload = _read_contract(quality_path)
    conventions = _read_contract(conventions_path)
    config = _read_contract(config_path)
    problems: list[str] = []
    codes = set(conventions.get("errors", {}).get("namespaces", {}).get("quality", {}))
    for code in payload.get("error_codes", []):
        if code not in codes:
            problems.append(f"quality error code {code!r} not registered")
    categories = payload.get("categories", {})
    for key in ("contents", "forms", "kinds", "gates", "filter_types"):
        if key not in categories:
            problems.append(f"quality categories missing {key}")
    batch = payload.get("request", {}).get("score_batch", {})
    if batch.get("endpoint") != "/api/quality/score_batch":
        problems.append("quality score_batch endpoint mismatch")
    body = batch.get("body", {})
    for field in ("items", "profile", "reason_language", "max_chars", "timeout", "filter_types"):
        if field not in body:
            problems.append(f"quality score_batch body missing {field}")
    response_fields = payload.get("response", {}).get("score_batch", {}).get("fields", {})
    for field in ("ok", "trace_id", "results", "error_code"):
        if field not in response_fields:
            problems.append(f"quality score_batch response missing {field}")
    keys = config.get("keys", {})
    for path in payload.get("config", {}).get("keys", {}):
        if path not in keys:
            problems.append(f"quality config key {path!r} missing in config.json")
    return problems


def check_summarize(
    summarize_path: Path,
    conventions_path: Path,
    config_path: Path,
) -> list[str]:
    payload = _read_contract(summarize_path)
    conventions = _read_contract(conventions_path)
    config = _read_contract(config_path)
    problems: list[str] = []
    entry = payload.get("entry", {})
    if entry.get("module") != "agent_gateway.services.summarize.summarize":
        problems.append("summarize entry module mismatch")
    env = entry.get("runtime_env", {})
    for key in (
        "memory_server_url",
        "gateway_home",
        "gateway_cache",
        "tenant_id",
        "tenant_root",
        "user_id",
    ):
        if not env.get(key):
            problems.append(f"summarize runtime_env missing {key}")
    runtime = _read_contract(summarize_path.parent / "runtime.json")
    tenant = runtime.get("tenant", {}) if isinstance(runtime, dict) else {}
    for env_key, runtime_key in (
        ("tenant_id", "id_env"),
        ("tenant_root", "root_env"),
        ("user_id", "user_env"),
    ):
        if env.get(env_key) and tenant.get(runtime_key) != env.get(env_key):
            problems.append(
                f"summarize runtime_env {env_key} mismatches runtime tenant.{runtime_key}"
            )
    if entry.get("cli", {}).get("exit_codes", {}).get("tenant_invalid") != 2:
        problems.append("summarize exit_codes.tenant_invalid must be 2")
    paths = payload.get("paths", {})
    for key in ("notes_dir", "cold_sync_db", "last_run", "lock"):
        if key not in paths:
            problems.append(f"summarize paths missing {key}")
    codes = set(conventions.get("errors", {}).get("namespaces", {}).get("summarize", {}))
    for code in payload.get("conventions", {}).get("error_codes", []):
        if code not in codes:
            problems.append(f"summarize error code {code!r} not registered")
    keys = config.get("keys", {})
    for path in payload.get("config", {}).get("keys", {}):
        if path not in keys:
            problems.append(f"summarize config key {path!r} missing in config.json")
    generated = ROOT / "Sources" / "Core" / "GatewayDomainContracts.swift"
    if generated.is_file():
        source = generated.read_text(encoding="utf-8")
        for key in ("cold_sync_db", "last_run", "lock"):
            value = paths.get(key)
            if isinstance(value, str) and f'"{value}"' not in source:
                problems.append(f"GatewayDomainContracts missing summarize path {key}={value!r}")
    return problems


def check_mesh(
    mesh_path: Path,
    conventions_path: Path,
    runtime_path: Path,
    mesh_client_path: Path | None = None,
) -> list[str]:
    payload = _read_contract(mesh_path)
    conventions = _read_contract(conventions_path)
    runtime = _read_contract(runtime_path)
    problems: list[str] = []
    enums = payload.get("enums", {})
    statuses = conventions.get("domain_statuses", {})
    if enums.get("service_statuses") != statuses.get("mesh_service"):
        problems.append("mesh service_statuses != conventions mesh_service")
    if enums.get("message_kinds") != statuses.get("mesh_message_kind"):
        problems.append("mesh message_kinds != conventions mesh_message_kind")
    host_used = enums.get("host_used", {})
    for value in host_used.get("kind", []):
        if value not in enums.get("service_kinds", []):
            problems.append(f"mesh host_used kind {value!r} not in service_kinds")
    for value in host_used.get("transport", []):
        if value not in enums.get("transports", []):
            problems.append(f"mesh host_used transport {value!r} not in transports")
    for value in host_used.get("message_kinds", []):
        if value not in enums.get("message_kinds", []):
            problems.append(f"mesh host_used message_kind {value!r} not registered")
    mesh_codes = set(conventions.get("errors", {}).get("namespaces", {}).get("mesh", {}))
    for code in payload.get("errors", {}).get("codes", []):
        if code not in mesh_codes:
            problems.append(f"mesh error code {code!r} not registered")
    runtime_fixed = runtime.get("fixed_identifiers", {})
    if runtime_fixed.get("mesh_gateway_name") != payload.get("gateway_card", {}).get("name"):
        problems.append("mesh gateway name != runtime fixed_identifiers")
    routes = {str(r.get("path")) for r in payload.get("routes", []) if isinstance(r, dict)}
    health_path = runtime.get("health", {}).get("endpoints", {}).get("mesh", {}).get("path")
    if health_path and health_path not in routes:
        problems.append(f"mesh routes missing health path {health_path}")
    if mesh_client_path is not None and mesh_client_path.is_file():
        source = mesh_client_path.read_text(encoding="utf-8")
        if "Generated by" in source and "GatewayMeshContract" in source:
            handler_by_key = {
                "health": "health",
                "register": "register",
                "deregister": "deregister",
                "send": "send",
                "heartbeat": "heartbeat",
                "services": "services",
            }
            route_by_handler = {
                str(r.get("handler")): str(r.get("path"))
                for r in payload.get("routes", [])
                if isinstance(r, dict)
            }
            generated = dict(
                re.findall(r'public static let (\w+)Path = "([^"]+)"', source)
            )
            for key, handler in handler_by_key.items():
                expected = route_by_handler.get(handler)
                if expected is None:
                    problems.append(f"mesh.json routes missing handler {handler!r}")
                elif generated.get(key) != expected:
                    problems.append(
                        f"GatewayMeshContract.{key}Path {generated.get(key)!r} != {expected!r}"
                    )
        else:
            for route_path in sorted(set(re.findall(r'"(/mesh/[a-z_]+)"', source))):
                if route_path not in routes:
                    problems.append(f"mesh client path {route_path!r} not in mesh routes")
    return problems



def check_observability(
    observability_path: Path,
    conventions_path: Path,
    memory_path: Path,
    proxy_path: Path,
    quality_path: Path,
    graph_protocol_path: Path,
    summarize_path: Path,
    llm_policy_path: Path | None = None,
) -> list[str]:
    payload = _read_contract(observability_path)
    conventions = _read_contract(conventions_path)
    memory = _read_contract(memory_path)
    proxy = _read_contract(proxy_path)
    quality = _read_contract(quality_path)
    graph_protocol = _read_contract(graph_protocol_path)
    summarize = _read_contract(summarize_path)
    problems: list[str] = []
    channels = payload.get("channels")
    events = payload.get("events")
    privacy = payload.get("privacy")
    if not isinstance(channels, dict) or not channels:
        return ["channels missing or empty"]
    if not isinstance(events, dict) or not events:
        return ["events missing or empty"]
    if not isinstance(privacy, dict):
        return ["privacy missing"]
    required_channels = {
        "server",
        "llm_client",
        "token_proxy",
        "quality",
        "graph",
        "summarize_error",
        "retrieval_trace",
        "swift_debug_llm",
    }
    missing_channels = sorted(required_channels - set(channels))
    if missing_channels:
        problems.append(f"channels missing: {missing_channels}")
    forbidden = privacy.get("forbidden_fields")
    controlled = privacy.get("controlled_trace_fields")
    if not isinstance(forbidden, list) or not forbidden:
        problems.append("privacy.forbidden_fields missing or empty")
        forbidden = []
    if not isinstance(controlled, dict):
        problems.append("privacy.controlled_trace_fields missing")
        controlled = {}
    forbidden_set = {str(item) for item in forbidden}
    if set(events) != set(channels):
        problems.append("events channels differ from channels")
    event_fields_map: dict[str, list[str]] = {}
    for channel, channel_spec in channels.items():
        if not isinstance(channel_spec, dict):
            problems.append(f"channel {channel!r} invalid")
            continue
        for field in ("path", "format", "rotation", "privacy_tier"):
            if not isinstance(channel_spec.get(field), str) or not channel_spec[field]:
                problems.append(f"channel {channel}: missing {field}")
        channel_events = channel_spec.get("events")
        if not isinstance(channel_events, list) or not channel_events:
            problems.append(f"channel {channel}: events missing or empty")
            continue
        if len(channel_events) != len(set(channel_events)):
            problems.append(f"channel {channel}: duplicate events")
        channel_payload = events.get(channel, {})
        if not isinstance(channel_payload, dict):
            problems.append(f"channel {channel}: event map invalid")
            continue
        if set(channel_payload) != set(channel_events):
            problems.append(f"channel {channel}: channel events != event map")
        for name, spec in channel_payload.items():
            if not isinstance(spec, dict):
                problems.append(f"{channel}.{name}: invalid event spec")
                continue
            required = spec.get("required_fields")
            optional = spec.get("optional_fields")
            controlled_fields = spec.get("controlled_fields")
            if not isinstance(required, list) or not required:
                problems.append(f"{channel}.{name}: required_fields missing or empty")
                required = []
            if not isinstance(optional, list):
                problems.append(f"{channel}.{name}: optional_fields must be a list")
                optional = []
            if not isinstance(controlled_fields, list):
                problems.append(f"{channel}.{name}: controlled_fields must be a list")
                controlled_fields = []
            for label, values in (
                ("required_fields", required),
                ("optional_fields", optional),
                ("controlled_fields", controlled_fields),
            ):
                if len(values) != len(set(values)):
                    problems.append(f"{channel}.{name}: duplicate {label}")
            fields = list(dict.fromkeys(required + optional + controlled_fields))
            if spec.get("internal_trace") != bool(controlled_fields):
                problems.append(f"{channel}.{name}: internal_trace mismatch controlled_fields")
            for field in controlled_fields:
                if field not in forbidden_set:
                    problems.append(
                        f"{channel}.{name}: controlled field {field!r} not in forbidden_fields"
                    )
            if (set(fields) - set(controlled_fields)) & forbidden_set:
                problems.append(
                    f"{channel}.{name}: event has forbidden field outside controlled_fields"
                )
            mapped = controlled.get(channel, {}).get(name, [])
            if mapped != controlled_fields:
                problems.append(f"{channel}.{name}: privacy controlled fields mismatch")
            existing = event_fields_map.get(name)
            if existing is not None and existing != fields:
                problems.append(f"event {name}: field definition differs across channels")
            event_fields_map.setdefault(name, fields)
    for channel, channel_controlled in controlled.items():
        for name in channel_controlled:
            if name not in events.get(channel, {}):
                problems.append(f"privacy controlled event unknown: {channel}.{name}")
    conventions_fields = conventions.get("logging", {}).get("fields", {})
    legacy_events = payload.get("conventions_logging_events")
    if not isinstance(legacy_events, list) or not legacy_events:
        problems.append("conventions_logging_events missing or empty")
        legacy_events = []
    if set(conventions_fields) != set(legacy_events):
        problems.append(
            "conventions.logging.fields events differ from conventions_logging_events: "
            f"{sorted(set(conventions_fields) ^ set(legacy_events))}"
        )
    for name in legacy_events:
        actual = conventions_fields.get(name)
        if name == "gateway_log":
            expected = payload.get("table_fields", {}).get("gateway_log", [])
        else:
            expected = event_fields_map.get(name, [])
        if actual != expected:
            problems.append(f"conventions.logging.fields.{name} differs from observability")
    if conventions_fields.get("gateway_log") != payload.get("table_fields", {}).get("gateway_log"):
        problems.append("gateway_log fields mismatch observability table_fields")
    if memory.get("schedules", {}).get("log_fields") != event_fields_map.get("schedule_run"):
        problems.append("memory.schedules.log_fields differs from observability")
    if proxy.get("response", {}).get("logging", {}).get("fields") != payload.get(
        "table_fields", {}
    ).get("gateway_log"):
        problems.append("proxy.response.logging.fields differs from observability")
    quality_events = quality.get("logs", {}).get("events", {})
    quality_channel_events = channels.get("quality", {}).get("events", [])
    if set(quality_events) != set(quality_channel_events):
        problems.append(
            "quality.logs.events set differs from observability quality channel"
        )
    for name in quality_channel_events:
        if quality_events.get(name, {}).get("fields") != event_fields_map.get(name):
            problems.append(f"quality.logs.events.{name} differs from observability")
    graph_log_fields = (
        graph_protocol.get("transport", {}).get("log", {}).get("fields")
    )
    if graph_log_fields != event_fields_map.get("graph_indexer"):
        problems.append("graph-protocol transport.log.fields differs from observability")
    trace = payload.get("trace", {})
    trace_id = conventions.get("ids", {}).get("trace_id", {})
    for key, expected in (
        ("header", trace_id.get("header")),
        ("pattern", trace_id.get("pattern")),
    ):
        if not expected or trace.get(key) != expected:
            problems.append(f"trace.{key} differs from conventions ids.trace_id")
    if not isinstance(trace.get("pattern"), str):
        problems.append("trace.pattern missing")
    else:
        try:
            re.compile(trace["pattern"])
        except re.error as exc:
            problems.append(f"trace.pattern invalid: {exc}")
    vocabulary = payload.get("error_vocabulary", {})
    statuses = conventions.get("domain_statuses", {})
    if vocabulary.get("schedule_run_statuses") != statuses.get("schedule_run_status"):
        problems.append("error_vocabulary.schedule_run_statuses differs from conventions")
    if vocabulary.get("quality_log_statuses") != statuses.get("quality_log"):
        problems.append("error_vocabulary.quality_log_statuses differs from conventions")
    summarize_codes = vocabulary.get("summarize_error_codes", [])
    summarize_legacy = (
        summarize.get("outputs", {}).get("error_log", {}).get("legacy_codes", [])
    )
    if not isinstance(summarize_codes, list) or not summarize_codes:
        problems.append("error_vocabulary.summarize_error_codes missing or empty")
    elif set(summarize_codes) != set(summarize_legacy):
        problems.append(
            "error_vocabulary.summarize_error_codes differs from summarize.json"
        )
    swift_events = events.get("swift_debug_llm", {})
    swift_fields: set[str] = set()
    for spec in swift_events.values():
        if not isinstance(spec, dict):
            continue
        for key in ("required_fields", "optional_fields", "controlled_fields"):
            swift_fields.update(str(item) for item in spec.get(key, []))
    swift_source_path = llm_policy_path or (
        ROOT / "Sources" / "Core" / "LLMCallPolicy.swift"
    )
    if swift_source_path.is_file():
        source = swift_source_path.read_text(encoding="utf-8")
        client_path = swift_source_path.parent / "OpenAIClient.swift"
        client_source = (
            client_path.read_text(encoding="utf-8") if client_path.is_file() else ""
        )
        combined = source + "\n" + client_source
        markers = sorted(
            {
                str(spec.get("marker", ""))
                for spec in swift_events.values()
                if isinstance(spec, dict) and spec.get("marker")
            }
        )
        if not markers:
            problems.append("swift_debug_llm markers missing")
        for marker in markers:
            if f'"{marker} ' not in combined:
                problems.append(f"Swift source missing {marker} debug marker")
        for event_name in swift_events:
            if f'"{event_name}"' not in combined:
                problems.append(
                    f"Swift source missing event {event_name!r}"
                )
        failure_block = source.split("public enum LLMFailureKind", 1)[-1].split(
            "public var isRetryable", 1
        )[0]
        swift_kinds: set[str] = set()
        for line in failure_block.splitlines():
            match = re.match(r'\s*case\s+(\w+)(?:\s*=\s*"([^"]+)")?', line)
            if match:
                swift_kinds.add(match.group(2) or match.group(1))
        expected_kinds = set(vocabulary.get("swift_llm_failure_kinds", []))
        if swift_kinds != expected_kinds:
            problems.append(
                "LLMFailureKind raw values differ from observability "
                f"swift_llm_failure_kinds: {sorted(swift_kinds ^ expected_kinds)}"
            )
        log_struct = source.split("struct LLMCallLogEvent", 1)[-1].split(
            "enum LLMCallLog", 1
        )[0]
        if "enum CodingKeys" not in log_struct:
            problems.append("LLMCallLogEvent CodingKeys missing")
        else:
            coding_block = log_struct.split("enum CodingKeys", 1)[1].split("}", 1)[0]
            coding_keys: set[str] = set()
            for line in coding_block.splitlines():
                match = re.match(r"\s*case\s+(.+)", line)
                if not match:
                    continue
                for part in match.group(1).split(","):
                    part = part.strip()
                    if not part:
                        continue
                    if "=" in part:
                        coding_keys.add(part.split("=", 1)[1].strip().strip('"'))
                    else:
                        coding_keys.add(part)
            if coding_keys != swift_fields:
                problems.append(
                    "LLMCallLogEvent CodingKeys differ from observability: "
                    f"{sorted(coding_keys ^ swift_fields)}"
                )
        arg_fields = {
            "label": "label",
            "kind": "kind",
            "attempt": "attempt",
            "attempts": "attempts",
            "durationMs": "duration_ms",
            "status": "status",
            "error": "error",
            "delayMs": "delay_ms",
            "tenantId": "tenant_id",
            "userId": "user_id",
            "scopeId": "scope_id",
            "agentId": "agent_id",
        }
        calls: dict[str, list[set[str]]] = {}
        cursor = 0
        token = "LLMCallLog.emit("
        while True:
            start = combined.find(token, cursor)
            if start < 0:
                break
            index = start + len(token)
            depth = 1
            while index < len(combined) and depth:
                if combined[index] == "(":
                    depth += 1
                elif combined[index] == ")":
                    depth -= 1
                index += 1
            block = combined[start:index]
            cursor = index
            event_match = re.search(r'event:\s*"([^"]+)"', block)
            if not event_match:
                continue
            event_name = event_match.group(1)
            keys = {"timestamp", "msg"}
            for arg, field in arg_fields.items():
                if re.search(rf"\b{arg}\s*:", block):
                    keys.add(field)
            if "kind" in keys:
                keys.add("retryable")
            calls.setdefault(event_name, []).append(keys)
        for event_name, spec in swift_events.items():
            if not isinstance(spec, dict):
                continue
            event_calls = calls.get(event_name, [])
            if not event_calls:
                problems.append(f"Swift source missing call site for {event_name!r}")
                continue
            required = {str(item) for item in spec.get("required_fields", [])}
            allowed = (
                required
                | {str(item) for item in spec.get("optional_fields", [])}
                | {str(item) for item in spec.get("controlled_fields", [])}
            )
            for keys in event_calls:
                if not required <= keys:
                    problems.append(
                        f"Swift {event_name} missing fields {sorted(required - keys)}"
                    )
                if not keys <= allowed:
                    problems.append(
                        f"Swift {event_name} unknown fields {sorted(keys - allowed)}"
                    )
    else:
        problems.append(f"LLMCallPolicy.swift missing: {swift_source_path}")
    return problems


def check_all(
    *,
    contracts_dir: Path,
    prompts_dir: Path,
    resources_dir: Path = RESOURCES,
) -> int:
    violations: list[str] = []
    violations.extend(f"contracts: {msg}" for msg in validate_contracts_dir(contracts_dir))
    checks = (
        ("env", lambda: check_env(contracts_dir / "env.json")),
        ("entries", lambda: check_entries(contracts_dir / "entries.json")),
        ("graph", lambda: check_graph(contracts_dir / "graph.json")),
        ("data", lambda: check_data(contracts_dir / "data.json")),
        ("config", lambda: check_config(contracts_dir / "config.json")),
        (
            "api",
            lambda: check_api(contracts_dir / "api.json", contracts_dir / "conventions.json"),
        ),
        (
            "tools",
            lambda: check_tools(contracts_dir / "tools.json", contracts_dir / "config.json"),
        ),
        (
            "graph-protocol",
            lambda: check_graph_protocol(
                contracts_dir / "graph-protocol.json", contracts_dir / "graph.json"
            ),
        ),
        (
            "runtime",
            lambda: check_runtime(contracts_dir / "runtime.json", contracts_dir / "conventions.json"),
        ),
        (
            "conventions",
            lambda: check_conventions(contracts_dir / "conventions.json"),
        ),
        (
            "prompts",
            lambda: check_prompts(
                contracts_dir / "prompts.json", prompts_dir, resources_dir
            ),
        ),
        (
            "memory",
            lambda: check_memory(
                contracts_dir / "memory.json",
                contracts_dir / "data.json",
                contracts_dir / "conventions.json",
            ),
        ),
        (
            "proxy",
            lambda: check_proxy(
                contracts_dir / "proxy.json",
                contracts_dir / "conventions.json",
                contracts_dir / "config.json",
                contracts_dir / "runtime.json",
            ),
        ),
        (
            "quality",
            lambda: check_quality(
                contracts_dir / "quality.json",
                contracts_dir / "conventions.json",
                contracts_dir / "config.json",
            ),
        ),
        (
            "summarize",
            lambda: check_summarize(
                contracts_dir / "summarize.json",
                contracts_dir / "conventions.json",
                contracts_dir / "config.json",
            ),
        ),
        (
            "mesh",
            lambda: check_mesh(
                contracts_dir / "mesh.json",
                contracts_dir / "conventions.json",
                contracts_dir / "runtime.json",
                ROOT / "Sources" / "Core" / "GatewayDomainContracts.swift",
            ),
        ),
        (
            "observability",
            lambda: check_observability(
                contracts_dir / "observability.json",
                contracts_dir / "conventions.json",
                contracts_dir / "memory.json",
                contracts_dir / "proxy.json",
                contracts_dir / "quality.json",
                contracts_dir / "graph-protocol.json",
                contracts_dir / "summarize.json",
                ROOT / "Sources" / "Core" / "LLMCallPolicy.swift",
            ),
        ),
    )
    counts: list[str] = []
    for name, func in checks:
        try:
            problems = func()
        except (OSError, json.JSONDecodeError, KeyError) as exc:
            violations.append(f"{name}: {exc}")
            continue
        if problems:
            violations.extend(f"{name}: {msg}" for msg in problems)
        else:
            counts.append(name)
    for message in violations:
        print(f"[contracts] violation: {message}", file=sys.stderr)
    if violations:
        print(f"[contracts] {len(violations)} violation(s)", file=sys.stderr)
        return 1
    print(f"[contracts] ok ({len(counts)} checks: {', '.join(counts)})")
    return 0
