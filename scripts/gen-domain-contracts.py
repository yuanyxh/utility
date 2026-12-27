#!/usr/bin/env python3
"""Generate Sources/Core/GatewayDomainContracts.swift from domain contracts."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_cli  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUTPUT = ROOT / "Sources" / "Core" / "GatewayDomainContracts.swift"
LOCAL_DIR = ROOT / "Sources" / "Gateway"
SIBLING_DIR = ROOT.parent / "agent-gateway" / "contracts"
REQUIRED = ("prompts", "proxy", "quality", "summarize", "mesh", "data")


def resolve_dir(arg: str | None) -> Path:
    if arg:
        return Path(arg)
    if all((LOCAL_DIR / f"{name}.json").is_file() for name in REQUIRED):
        return LOCAL_DIR
    return SIBLING_DIR


def load(contracts: Path, name: str) -> dict:
    return json.loads((contracts / f"{name}.json").read_text(encoding="utf-8"))


def swift(value: object) -> str:
    return json.dumps(value, ensure_ascii=False)


def array(values: list[str]) -> str:
    return "[" + ", ".join(swift(value) for value in values) + "]"


def int_array(values: list[int]) -> str:
    return "[" + ", ".join(str(int(value)) for value in values) + "]"


def render(contracts: Path) -> str:
    prompts = load(contracts, "prompts")
    proxy = load(contracts, "proxy")
    quality = load(contracts, "quality")
    summarize = load(contracts, "summarize")
    mesh = load(contracts, "mesh")
    data = load(contracts, "data")
    for name, payload in (("prompts", prompts), ("proxy", proxy), ("quality", quality), ("summarize", summarize), ("mesh", mesh), ("data", data)):
        if not isinstance(payload.get("contract_version"), int):
            raise ValueError(f"{name}.json contract_version missing")
    data_files = {
        str(item.get("name")): item
        for item in data.get("files", [])
        if isinstance(item, dict) and item.get("name")
    }
    data_constants = (
        ("memoryGraphDB", "memory_graph.sqlite"),
        ("consolidationState", "consolidation_state.json"),
        ("retrievalThresholds", "retrieval_thresholds.json"),
        ("tokenUsageDB", "token_usage.sqlite"),
        ("toolOutputDB", "tool_output.sqlite"),
    )
    for prop, file_name in data_constants:
        if file_name not in data_files:
            raise ValueError(f"data.json missing file {file_name} for {prop}")
        if not data_files[file_name].get("archive"):
            raise ValueError(f"data.json file {file_name} must be archivable")
    baseline = prompts.get("baseline_language")
    if not baseline:
        raise ValueError("prompts.json baseline_language missing")
    prompt_groups = prompts.get("groups")
    if not isinstance(prompt_groups, list) or not prompt_groups:
        raise ValueError("prompts.json groups missing")
    proxy_module = proxy.get("entry", {}).get("module")
    if not proxy_module:
        raise ValueError("proxy.json entry.module missing")
    summarize_module = summarize.get("entry", {}).get("module")
    if not summarize_module:
        raise ValueError("summarize.json entry.module missing")
    loader = prompts.get("loader", {})
    llm = prompts.get("llm", {})
    if not isinstance(llm, dict):
        raise ValueError("prompts.json llm missing")
    folding = llm.get("system_prompt_folding", {})
    fold_format = folding.get("format")
    retry = llm.get("retry", {})
    retry_max = retry.get("max_attempts")
    retry_delay = retry.get("base_delay_seconds")
    retryable_kinds = retry.get("retryable_kinds")
    failure_kinds = llm.get("failure_kinds")
    headers = llm.get("headers", {})
    openai_headers = headers.get("openai", {}) if isinstance(headers, dict) else {}
    internal_route = openai_headers.get("internal_route")
    internal_route_value = openai_headers.get("internal_route_value")
    internal_token_header = openai_headers.get("internal_token")
    if not all(
        isinstance(value, str) and value
        for value in (internal_route, internal_route_value, internal_token_header)
    ):
        raise ValueError("prompts.json llm.headers.openai internal routing fields missing")
    status = llm.get("status_classification", {})
    if not isinstance(status, dict):
        raise ValueError("prompts.json status_classification missing")
    auth_statuses = status.get("auth")
    quota_statuses = status.get("quota")
    rate_statuses = status.get("rate_limit")
    server_status = status.get("server")
    default_status_kind = status.get("default")
    status_lists = (auth_statuses, quota_statuses, rate_statuses)
    if (
        not isinstance(fold_format, str)
        or not fold_format
        or not isinstance(retry_max, int)
        or isinstance(retry_max, bool)
        or not isinstance(retry_delay, (int, float))
        or isinstance(retry_delay, bool)
        or not isinstance(retryable_kinds, list)
        or not retryable_kinds
        or not isinstance(failure_kinds, list)
        or not failure_kinds
        or not all(isinstance(items, list) and items for items in status_lists)
        or not all(
            isinstance(item, int) and not isinstance(item, bool)
            for items in status_lists
            for item in items
        )
        or not isinstance(server_status, dict)
        or not isinstance(server_status.get("min"), int)
        or not isinstance(server_status.get("max"), int)
        or not isinstance(default_status_kind, str)
        or not default_status_kind
    ):
        raise ValueError("prompts.json llm contract fields missing")
    reload_info = loader.get("cache", {}).get("reload_endpoint", {})
    override_source = loader.get("override_dir")
    if not isinstance(override_source, str) or not override_source:
        raise ValueError("prompts.json loader.override_dir missing")
    override_parts = [part for part in override_source.strip("<>").split("/") if part]
    if not override_parts:
        raise ValueError("prompts.json loader.override_dir invalid")
    override_dir = override_parts[-1]
    fallback = loader.get("fallback_language")
    system_delim = folding.get("system_prompts_delimiter")
    content_delim = folding.get("content_delimiter")
    reload_path = reload_info.get("path")
    reload_method = reload_info.get("method")
    if not fallback or not system_delim or not content_delim or not reload_path or not reload_method:
        raise ValueError("prompts.json missing loader/folding/reload fields")
    if not isinstance(quality.get("filter_types_info"), dict):
        raise ValueError("quality.json filter_types_info missing")
    filter_normalization = quality["filter_types_info"].get("normalization")
    filter_accepted = quality["filter_types_info"].get("accepted")
    if not filter_normalization or not filter_accepted:
        raise ValueError("quality.json filter_types_info fields missing")
    proxy_routes = {str(r.get("path")): r for r in proxy.get("routes", [])}
    for path in ("/usage/summary", "/health"):
        if path not in proxy_routes:
            raise ValueError(f"proxy.json missing route {path}")
    quality_categories = quality.get("categories", {})
    for key in ("contents", "forms", "kinds", "gates"):
        if not isinstance(quality_categories.get(key), list):
            raise ValueError(f"quality.json categories.{key} missing")
    batch = quality.get("request", {}).get("score_batch", {})
    batch_endpoint = batch.get("endpoint")
    if not isinstance(batch.get("body"), dict) or not batch["body"]:
        raise ValueError("quality.json score_batch.body missing")
    if batch_endpoint != "/api/quality/score_batch":
        raise ValueError("quality.json score_batch endpoint mismatch")
    summarize_env = summarize.get("entry", {}).get("runtime_env", {})
    summarize_paths = summarize.get("paths", {})
    memory_env = summarize_env.get("memory_server_url")
    if not memory_env:
        raise ValueError("summarize.json runtime_env.memory_server_url missing")
    for key in ("cold_sync_db", "last_run", "lock"):
        if not isinstance(summarize_paths.get(key), str) or not summarize_paths[key]:
            raise ValueError(f"summarize.json paths.{key} missing")
    mesh_enums = mesh.get("enums", {})
    host_used = mesh_enums.get("host_used", {})
    capabilities = host_used.get("capability", [])
    if not capabilities:
        raise ValueError("mesh.json host_used.capability missing")
    for key in ("kind", "transport"):
        if not isinstance(host_used.get(key), list) or not host_used[key]:
            raise ValueError(f"mesh.json host_used.{key} missing")
    route_by_handler = {
        str(route.get("handler")): str(route.get("path"))
        for route in mesh.get("routes", [])
        if isinstance(route, dict)
    }
    mesh_routes = {
        "register": "/mesh/register",
        "deregister": "/mesh/deregister",
        "send": "/mesh/send",
        "heartbeat": "/mesh/heartbeat",
        "services": "/mesh/services",
        "health": "/mesh/health",
    }
    missing_handlers = sorted(set(mesh_routes) - set(route_by_handler))
    if missing_handlers:
        raise ValueError(f"mesh.json routes missing handlers: {missing_handlers}")
    for key in list(mesh_routes):
        mesh_routes[key] = route_by_handler[key]
    inbox_format = mesh.get("inbox", {}).get("format")
    if not isinstance(inbox_format, str) or not inbox_format:
        raise ValueError("mesh.json inbox.format missing")
    lines = [
        "// Generated by scripts/gen-domain-contracts.py from gateway domain contracts. Do not edit.",
        "import Foundation",
        "",
        "public enum GatewayPromptContract {",
        f"    public static let contractVersion = {prompts.get('contract_version', 1)}",
        f"    public static let baselineLanguage = {swift(prompts.get('baseline_language', 'zh-Hans'))}",
        f"    public static let fallbackLanguage = {swift(fallback)}",
        f"    public static let overrideDirName = {swift(override_dir or 'prompts')}",
        f"    public static let systemPromptsDelimiter = {swift(system_delim)}",
        f"    public static let contentDelimiter = {swift(content_delim)}",
        f"    public static let systemPromptFoldFormat = {swift(fold_format)}",
        f"    public static let llmMaxRetryAttempts = {int(retry_max)}",
        f"    public static let llmRetryBaseDelay: Double = {float(retry_delay)}",
        "    public static let llmRetryableKinds: [String] = "
        + array([str(item) for item in retryable_kinds]),
        "    public static let llmFailureKinds: [String] = "
        + array([str(item) for item in failure_kinds]),
        "    public static let llmHttpAuthStatuses: [Int] = "
        + int_array(auth_statuses),
        "    public static let llmHttpQuotaStatuses: [Int] = "
        + int_array(quota_statuses),
        "    public static let llmHttpRateLimitStatuses: [Int] = "
        + int_array(rate_statuses),
        f"    public static let llmHttpServerMinStatus = {int(server_status['min'])}",
        f"    public static let llmHttpServerMaxStatus = {int(server_status['max'])}",
        f"    public static let llmHttpDefaultFailureKind = {swift(default_status_kind)}",
        f"    public static let llmInternalRouteHeader = {swift(internal_route)}",
        f"    public static let llmInternalRouteStrict = {swift(internal_route_value)}",
        f"    public static let llmInternalTokenHeader = {swift(internal_token_header)}",
        f"    public static let reloadEndpoint = {swift(reload_path)}",
        f"    public static let reloadMethod = {swift(reload_method)}",
        "    public static let promptGroups: [String] = "
        + array([str(item) for item in prompts.get("groups", [])]),
        "}",
        "",
        "public enum GatewayProxyContract {",
        f"    public static let contractVersion = {proxy.get('contract_version', 1)}",
        f"    public static let usageSummaryPath = {swift('/usage/summary')}",
        f"    public static let healthPath = {swift(str(proxy_routes['/health'].get('path')))}",
        f"    public static let module = {swift(proxy.get('entry', {}).get('module', ''))}",
        "}",
        "",
        "public enum GatewayQualityContract {",
        f"    public static let contractVersion = {quality.get('contract_version', 1)}",
        f"    public static let scoreBatchEndpoint = {swift(batch_endpoint)}",
        "    public static let contents: [String] = " + array(quality_categories["contents"]),
        "    public static let forms: [String] = " + array(quality_categories["forms"]),
        "    public static let kinds: [String] = " + array(quality_categories["kinds"]),
        "    public static let gates: [String] = " + array(quality_categories["gates"]),
        "    public static let scoreBatchBodyFields: [String] = "
        + array([str(key) for key in batch.get("body", {})]),
        "    public static let scoreBatchRequiredFields: [String] = "
        + array(
            [
                str(key)
                for key, spec in batch.get("body", {}).items()
                if isinstance(spec, dict) and spec.get("required")
            ]
        ),
        "    public static let filterTypesNormalization = " + swift(filter_normalization),
        "    public static let filterTypesAccepted = " + swift(filter_accepted),
        "}",
        "",
        "public enum GatewaySummarizeContract {",
        f"    public static let contractVersion = {summarize.get('contract_version', 1)}",
        f"    public static let module = {swift(summarize.get('entry', {}).get('module', ''))}",
        f"    public static let memoryServerURLEnv = {swift(memory_env)}",
        f"    public static let coldSyncDB = {swift(summarize_paths['cold_sync_db'])}",
        f"    public static let lastRunFile = {swift(summarize_paths['last_run'])}",
        f"    public static let lockFile = {swift(summarize_paths['lock'])}",
        "}",
        "",
        "public enum GatewayDataContract {",
        f"    public static let contractVersion = {data.get('contract_version', 1)}",
    ]
    for prop, file_name in data_constants:
        lines.append(f"    public static let {prop} = {swift(file_name)}")
    lines += [
        "}",
        "",
        "public enum GatewayMeshContract {",
        f"    public static let contractVersion = {mesh.get('contract_version', 1)}",
        f"    public static let hostKind = {swift(host_used['kind'][0])}",
        f"    public static let hostTransport = {swift(host_used['transport'][0])}",
        f"    public static let hostCapability = {swift(capabilities[0])}",
        f"    public static let defaultStatus = {swift(mesh['service_card']['defaults']['status'])}",
        f"    public static let inboxSuffix = {swift('.' + str(inbox_format))}",
        f"    public static let healthPath = {swift(mesh_routes['health'])}",
        f"    public static let registerPath = {swift(mesh_routes['register'])}",
        f"    public static let deregisterPath = {swift(mesh_routes['deregister'])}",
        f"    public static let sendPath = {swift(mesh_routes['send'])}",
        f"    public static let heartbeatPath = {swift(mesh_routes['heartbeat'])}",
        f"    public static let servicesPath = {swift(mesh_routes['services'])}",
        "}",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    args = contract_cli.generator_args(DEFAULT_OUTPUT, contract_flag="--contracts-dir")
    contracts = resolve_dir(args.contracts_dir)
    return contract_cli.run_generator(
        tag="domain-contracts",
        output=Path(args.output),
        check=args.check,
        ok_detail=f"{Path(args.output).name} matches domain contracts",
        render=lambda: render(contracts),
    )


if __name__ == "__main__":
    sys.exit(main())
