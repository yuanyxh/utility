#!/usr/bin/env python3
"""Generate Sources/Core/ProtocolConventions.swift from conventions.json."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUTPUT = ROOT / "Sources" / "Core" / "ProtocolConventions.swift"
SIBLING_CONTRACT = ROOT.parent / "agent-gateway" / "contracts" / "conventions.json"
LOCAL_CONTRACT = ROOT / "Sources" / "Gateway" / "conventions.json"
SWIFT_KEYWORDS = {
    "case",
    "class",
    "default",
    "enum",
    "extension",
    "func",
    "import",
    "in",
    "internal",
    "let",
    "operator",
    "private",
    "protocol",
    "public",
    "return",
    "static",
    "struct",
    "switch",
    "typealias",
    "var",
    "where",
}
IDENTIFIER_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
SWIFT_TYPE_KEYWORDS = SWIFT_KEYWORDS | {
    "Any",
    "AnyObject",
    "Error",
    "Protocol",
    "Self",
    "Type",
}


def resolve_contract(arg: str | None) -> Path:
    if arg:
        return Path(arg)
    if LOCAL_CONTRACT.is_file():
        return LOCAL_CONTRACT
    return SIBLING_CONTRACT


def camel(text: str) -> str:
    parts = [part for part in text.split("_") if part]
    if not parts:
        raise ValueError(f"empty identifier from {text!r}")
    head = parts[0].lower()
    tail = "".join(part[:1].upper() + part[1:] for part in parts[1:])
    name = head + tail
    return f"`{name}`" if name in SWIFT_KEYWORDS else name


def pascal(text: str) -> str:
    parts = [part for part in text.split("_") if part]
    name = "".join(part[:1].upper() + part[1:] for part in parts)
    if not name or not IDENTIFIER_RE.match(name):
        raise ValueError(f"invalid Swift type name from {text!r}")
    return f"`{name}`" if name in SWIFT_TYPE_KEYWORDS else name


def swift_string(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def require(mapping: dict, path: list[str]):
    current = mapping
    for key in path:
        if not isinstance(current, dict) or key not in current:
            raise ValueError(f"missing conventions key: {'.'.join(path)}")
        current = current[key]
    return current


def validate(conventions: dict) -> None:
    if conventions.get("contract_version") != 1:
        raise ValueError("contract_version must be 1")
    errors = require(conventions, ["errors", "namespaces"])
    if not isinstance(errors, dict) or not errors:
        raise ValueError("errors.namespaces must be non-empty")
    for namespace, codes in errors.items():
        pascal(namespace)
        if not isinstance(codes, dict) or not codes:
            raise ValueError(f"errors.namespaces.{namespace} must be non-empty")
        seen: set[str] = set()
        for code, spec in codes.items():
            name = camel(code)
            if name in seen:
                raise ValueError(f"identifier collision in {namespace}: {name}")
            seen.add(name)
            status = spec.get("http_status") if isinstance(spec, dict) else None
            if status is not None and (
                not isinstance(status, int) or isinstance(status, bool) or not 100 <= status <= 599
            ):
                raise ValueError(f"invalid http_status for {namespace}.{code}: {status!r}")
    for group, values in require(conventions, ["domain_statuses"]).items():
        pascal(group)
        if not isinstance(values, list) or not values:
            raise ValueError(f"domain_statuses.{group} must be non-empty")
        seen = set()
        for value in values:
            if not isinstance(value, str) or not value:
                raise ValueError(f"invalid status in {group}: {value!r}")
            name = camel(value)
            if name in seen:
                raise ValueError(f"identifier collision in {group}: {name}")
            seen.add(name)
    require(conventions, ["response_envelopes", "success", "shape", "ok"])
    require(conventions, ["response_envelopes", "error", "shape", "ok"])
    require(conventions, ["response_envelopes", "error", "shape", "error_code"])
    require(conventions, ["response_envelopes", "legacy_error", "shape", "error"])
    require(conventions, ["health", "status_field"])
    require(conventions, ["health", "error_field"])
    require(conventions, ["health", "statuses"])
    require(conventions, ["ids", "trace_id", "header"])
    require(conventions, ["ids", "trace_id", "prefix"])
    require(conventions, ["time", "standard"])
    require(conventions, ["pagination", "truncation", "values"])
    if "ok" not in conventions["health"]["statuses"]:
        raise ValueError("health.statuses must include 'ok'")
    for pattern in [
        require(conventions, ["time", "pattern"]),
        require(conventions, ["ids", "trace_id", "pattern"]),
    ]:
        re.compile(pattern)


def require_contract_version(contract: dict) -> int:
    version = contract.get("contract_version")
    if not isinstance(version, int) or isinstance(version, bool) or version != 1:
        raise ValueError("contract_version missing or != 1")
    return version


def render(conventions: dict) -> str:
    require_contract_version(conventions)
    validate(conventions)
    lines: list[str] = [
        "// Generated by scripts/gen-conventions.py from contracts/conventions.json. Do not edit.",
        "import Foundation",
        "",
        "public enum ProtocolConventions {",
        f"    public static let contractVersion = {conventions['contract_version']}",
        f"    public static let fieldNameStyle = {swift_string(conventions['naming']['field_style'])}",
        "",
        "    public enum Envelope {",
        f"        public static let ok = {swift_string('ok')}",
        f"        public static let errorCode = {swift_string('error_code')}",
        f"        public static let detail = {swift_string('detail')}",
        f"        public static let legacyError = {swift_string('error')}",
        "    }",
        "",
        "    public enum Trace {",
        f"        public static let header = {swift_string(conventions['ids']['trace_id']['header'])}",
        f"        public static let prefix = {swift_string(conventions['ids']['trace_id']['prefix'])}",
        "    }",
        "",
        "    public enum Time {",
        f"        public static let standard = {swift_string(conventions['time']['standard'])}",
        f"        public static let timezone = {swift_string(conventions['time']['timezone'])}",
        f"        public static let precision = {swift_string(conventions['time']['precision'])}",
        f"        public static let outputFormat = {swift_string(conventions['time']['output_format'])}",
        "    }",
        "",
        "    public enum Health {",
        f"        public static let statusField = {swift_string(conventions['health']['status_field'])}",
        f"        public static let errorField = {swift_string(conventions['health']['error_field'])}",
        f"        public static let serviceField = {swift_string('service')}",
        f"        public static let statusOK = {swift_string('ok')}",
        "    }",
        "",
        "    public enum TruncatedBy {",
    ]
    for value in conventions["pagination"]["truncation"]["values"]:
        lines.append(f"        public static let {camel(value)} = {swift_string(value)}")
    lines += ["    }", "", "    public enum ErrorCode {"]
    for namespace, codes in conventions["errors"]["namespaces"].items():
        lines.append(f"        public enum {pascal(namespace)} {{")
        for code in codes:
            lines.append(f"            public static let {camel(code)} = {swift_string(code)}")
        lines.append("        }")
    lines += ["    }", "", "    public enum DomainStatus {"]
    for group, values in conventions["domain_statuses"].items():
        lines.append(f"        public enum {pascal(group)} {{")
        for value in values:
            lines.append(f"            public static let {camel(value)} = {swift_string(value)}")
        lines.append("        }")
    lines += ["    }", "}", ""]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract")
    parser.add_argument("--output", default=str(DEFAULT_OUTPUT))
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    contract_path = resolve_contract(args.contract)
    if not contract_path.is_file():
        print(f"[conventions] missing contract: {contract_path}", file=sys.stderr)
        return 1
    try:
        conventions = json.loads(contract_path.read_text(encoding="utf-8"))
        rendered = render(conventions)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"[conventions] error: {exc}", file=sys.stderr)
        return 1
    output = Path(args.output)
    if args.check:
        if not output.is_file():
            print(f"[conventions] missing generated file: {output}", file=sys.stderr)
            return 1
        if output.read_text(encoding="utf-8") != rendered:
            print(f"[conventions] drift: {output} differs from generator output", file=sys.stderr)
            return 1
        print(f"[conventions] ok ({output.name} matches conventions.json)")
        return 0
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(rendered, encoding="utf-8")
    print(f"[conventions] generated {output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
