#!/usr/bin/env python3
"""Generate Sources/Core/GatewayRuntimeContract.swift from runtime.json."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_cli  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUTPUT = ROOT / "Sources" / "Core" / "GatewayRuntimeContract.swift"
SIBLING_CONTRACT = ROOT.parent / "agent-gateway" / "contracts" / "runtime.json"
LOCAL_CONTRACT = ROOT / "Sources" / "Gateway" / "runtime.json"


def _service(services: dict, key: str) -> dict:
    service = services.get(key)
    if not isinstance(service, dict) or not isinstance(service.get("name"), str):
        raise ValueError(f"runtime.json services.{key}.name missing")
    return service


def _list(value: object, label: str) -> list[str]:
    if not isinstance(value, list) or not value or not all(isinstance(v, str) for v in value):
        raise ValueError(f"runtime.json missing {label}")
    return value


def render(contract: dict) -> str:
    contract_cli.require_contract_version(contract)
    services = contract.get("services", {})
    edge = _service(services, "gatewayEdge")
    memory = _service(services, "memoryWorker")
    scheduler = _service(services, "schedulerWorker")
    proxy = _service(services, "proxy")
    edge_port = edge.get("port", {}).get("launcher_base_port")
    proxy_port = proxy.get("port", {}).get("launcher_base_port")
    if not isinstance(edge_port, int) or not isinstance(proxy_port, int):
        raise ValueError("runtime.json services missing launcher_base_port")
    health = contract.get("health", {})
    endpoints = health.get("endpoints", {})
    edge_health = endpoints.get("gatewayEdge", {})
    mesh_health = endpoints.get("mesh", {})
    health_path = edge_health.get("path") or edge.get("health_path") or ""
    health_template = contract.get("health", {}).get("probe", {}).get("url_template", "")
    if not health_path or not health_template:
        raise ValueError("runtime.json health endpoints or probe template missing")
    paths = contract.get("paths", {})
    tenant = contract.get("tenant", {})
    env_names = {
        "gatewayHomeEnv": paths.get("gateway_home", {}).get("env", ""),
        "gatewayCacheEnv": paths.get("gateway_cache", {}).get("env", ""),
        "gatewayConfigEnv": paths.get("config_file", {}).get("env", ""),
        "gatewayEdgePortEnv": edge.get("port", {}).get("env", ""),
        "proxyPortEnv": proxy.get("port", {}).get("env", ""),
        "tenantIDEnv": tenant.get("id_env", ""),
        "tenantRootEnv": tenant.get("root_env", ""),
        "userIDEnv": tenant.get("user_env", ""),
    }
    missing_env = [name for name, value in env_names.items() if not value]
    if missing_env:
        raise ValueError(f"runtime.json missing env names: {missing_env}")
    default_tenant = tenant.get("default_tenant_id", "")
    if not default_tenant:
        raise ValueError("runtime.json missing tenant.default_tenant_id")
    state = contract.get("runtime_state", {})
    runtime_dir = state.get("dir", "")
    state_fields = state.get("fields", {})
    if not runtime_dir or not all(
        field in state_fields for field in ("service", "pid", "startedAt")
    ):
        raise ValueError("runtime.json runtime_state dir or fields missing")
    expected_service = edge_health.get("expected_service") or edge.get(
        "health_response_expected", {}
    ).get("service", "")
    edge_signals = _list(
        edge.get("ready_signals", {}).get("values"), "gatewayEdge ready signals"
    )
    memory_signals = _list(
        memory.get("ready_signals", {}).get("values"), "memoryWorker ready signals"
    )
    scheduler_signals = _list(
        scheduler.get("ready_signals", {}).get("values"),
        "schedulerWorker ready signals",
    )
    fixed = contract.get("fixed_identifiers", {})
    mesh_name = mesh_health.get("expected_gateway_name") or fixed.get(
        "mesh_gateway_name", ""
    )
    mesh_caps = _list(fixed.get("mesh_gateway_capabilities"), "mesh capabilities")
    mesh_path = mesh_health.get("path", "")
    status_enum = _list(health.get("status_enum"), "health.status_enum")
    if health.get("status_ok") != "ok" or "ok" not in status_enum:
        raise ValueError("runtime.json health.status_ok/status_enum missing or invalid")
    seen_status = set()
    for value in status_enum:
        name = "healthStatus" + value.title()
        if name in seen_status:
            raise ValueError(f"identifier collision in health.status_enum: {name}")
        seen_status.add(name)
    if "proxy_health_has_no_service_field" not in fixed:
        raise ValueError("runtime.json fixed_identifiers.proxy_health_has_no_service_field missing")
    if not expected_service:
        raise ValueError("runtime.json missing gatewayEdge service identity")
    if not mesh_name or not mesh_path:
        raise ValueError("runtime.json missing mesh identity or health path")
    memory_socket = memory.get("socket", {}).get("relative_path", "")
    scheduler_socket = scheduler.get("socket", {}).get("relative_path", "")
    if not memory_socket or not scheduler_socket:
        raise ValueError("runtime.json missing worker socket relative paths")
    lines = [
        "// Generated by scripts/gen-runtime-contract.py from contracts/runtime.json. Do not edit.",
        "import Foundation",
        "",
        "public enum GatewayRuntimeContract {",
        f"    public static let contractVersion = {contract.get('contract_version', 1)}",
        f"    public static let gatewayEdgeService = {json.dumps(edge['name'])}",
        f"    public static let memoryWorkerService = {json.dumps(memory['name'])}",
        f"    public static let schedulerWorkerService = {json.dumps(scheduler['name'])}",
        f"    public static let proxyService = {json.dumps(proxy['name'])}",
        f"    public static let gatewayEdgeBasePort = {edge_port}",
        f"    public static let proxyBasePort = {proxy_port}",
        f"    public static let gatewayHomeEnv = {json.dumps(env_names['gatewayHomeEnv'])}",
        f"    public static let gatewayCacheEnv = {json.dumps(env_names['gatewayCacheEnv'])}",
        f"    public static let gatewayConfigEnv = {json.dumps(env_names['gatewayConfigEnv'])}",
        f"    public static let gatewayEdgePortEnv = {json.dumps(env_names['gatewayEdgePortEnv'])}",
        f"    public static let proxyPortEnv = {json.dumps(env_names['proxyPortEnv'])}",
        f"    public static let tenantIDEnv = {json.dumps(env_names['tenantIDEnv'])}",
        f"    public static let tenantRootEnv = {json.dumps(env_names['tenantRootEnv'])}",
        f"    public static let userIDEnv = {json.dumps(env_names['userIDEnv'])}",
        f"    public static let defaultTenantID = {json.dumps(default_tenant)}",
        f"    public static let runtimeDir = {json.dumps(runtime_dir)}",
        f"    public static let stateServiceField = {json.dumps('service')}",
        f"    public static let statePortField = {json.dumps('port')}",
        f"    public static let statePIDField = {json.dumps('pid')}",
        f"    public static let stateStartedAtField = {json.dumps('startedAt')}",
        f"    public static let healthPath = {json.dumps(health_path)}",
        f"    public static let healthURLTemplate = {json.dumps(health_template)}",
        *[
            f"    public static let healthStatus{value.title()} = {json.dumps(value)}"
            for value in status_enum
        ],
        f"    public static let gatewayEdgeExpectedService = {json.dumps(expected_service)}",
        f"    public static let gatewayEdgeReadySignals: [String] = {json.dumps(edge_signals)}",
        f"    public static let gatewayEdgeStopTimeoutSeconds = {float(edge.get('stop_timeout_seconds', 5.0))}",
        f"    public static let memoryWorkerSocketRelativePath = {json.dumps(memory_socket)}",
        f"    public static let memoryWorkerReadySignals: [String] = {json.dumps(memory_signals)}",
        f"    public static let memoryWorkerStopTimeoutSeconds = {float(memory.get('stop_timeout_seconds', 5.0))}",
        f"    public static let schedulerWorkerSocketRelativePath = {json.dumps(scheduler_socket)}",
        f"    public static let schedulerWorkerReadySignals: [String] = {json.dumps(scheduler_signals)}",
        f"    public static let schedulerWorkerStopTimeoutSeconds = {float(scheduler.get('stop_timeout_seconds', 5.0))}",
        f"    public static let meshHealthPath = {json.dumps(mesh_path)}",
        f"    public static let meshGatewayName = {json.dumps(mesh_name)}",
        f"    public static let meshGatewayCapabilities: [String] = {json.dumps(mesh_caps)}",
        f"    public static let proxyHealthHasNoServiceField = {json.dumps(bool(fixed['proxy_health_has_no_service_field'])).lower()}",
        "    public static func healthURL(port: Int) -> String {",
        '        healthURLTemplate.replacingOccurrences(of: "{port}", with: String(port))',
        "    }",
        "}",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    args = contract_cli.generator_args(DEFAULT_OUTPUT)
    contract_path = contract_cli.resolve_contract_path(
        args.contract, (LOCAL_CONTRACT, SIBLING_CONTRACT)
    )
    return contract_cli.run_json_generator(
        tag="runtime-contract",
        contract_path=contract_path,
        output=Path(args.output),
        check=args.check,
        source_name="runtime.json",
        render=render,
    )


if __name__ == "__main__":
    sys.exit(main())
