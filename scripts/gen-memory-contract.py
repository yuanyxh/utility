#!/usr/bin/env python3
"""Generate Sources/Core/GatewayMemoryContract.swift from memory.json."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_cli  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUTPUT = ROOT / "Sources" / "Core" / "GatewayMemoryContract.swift"
SIBLING_CONTRACT = ROOT.parent / "agent-gateway" / "contracts" / "memory.json"
LOCAL_CONTRACT = ROOT / "Sources" / "Gateway" / "memory.json"


def render(contract: dict) -> str:
    contract_cli.require_contract_version(contract)
    snapshot = contract.get("snapshot", {})
    embedder = contract.get("embedder", {})
    default = embedder.get("default", {})
    collections = contract.get("collections", {})
    identities = collections.get("identities", {})
    schedules = contract.get("schedules", {})
    hot = collections.get("hot", {})
    schema = snapshot.get("schema")
    version = snapshot.get("schema_version")
    if contract.get("contract_version") != 1:
        raise ValueError("memory.json contract_version mismatch")
    if not isinstance(contract.get("memory_schema_version"), int) or contract["memory_schema_version"] <= 0:
        raise ValueError("memory.json memory_schema_version missing")
    if not isinstance(schema, str) or not schema or not isinstance(version, int):
        raise ValueError("memory.json snapshot schema/schema_version missing")
    required_fields = snapshot.get("manifest_required_fields", [])
    if not isinstance(required_fields, list) or not required_fields:
        raise ValueError("memory.json snapshot manifest_required_fields missing")
    embedder_fields = snapshot.get("embedder_identity_fields", [])
    store_ids = snapshot.get("store_ids", [])
    collection_fields = snapshot.get("collection_required_fields", [])
    shard_fields = snapshot.get("shard_required_fields", [])
    top_shard_fields = snapshot.get("top_shard_required_fields", [])
    vector_kinds = snapshot.get("vector_config_kinds", [])
    for name, values in (
        ("embedder_identity_fields", embedder_fields),
        ("store_ids", store_ids),
        ("collection_required_fields", collection_fields),
        ("shard_required_fields", shard_fields),
        ("top_shard_required_fields", top_shard_fields),
        ("vector_config_kinds", vector_kinds),
    ):
        if (
            not isinstance(values, list)
            or not values
            or not all(isinstance(item, str) and item for item in values)
        ):
            raise ValueError(f"memory.json snapshot {name} missing")
    for key in ("model", "tag", "dims", "identity", "query_prefix", "doc_prefix", "max_tokens"):
        if key not in default:
            raise ValueError(f"memory.json embedder.default.{key} missing")
    if not hot.get("archive_collection_suffix"):
        raise ValueError("memory.json collections.hot.archive_collection_suffix missing")
    legacy_tag = identities.get("legacy_tag") or embedder.get("legacy_tag")
    if not legacy_tag:
        raise ValueError("memory.json embedder legacy_tag missing")
    hot_base = hot.get("current_root_name")
    if not hot_base:
        raise ValueError("memory.json collections.hot.current_root_name missing")
    status_values = snapshot.get("status_values", [])
    restore_values = snapshot.get("restore_status_values", [])
    tasks = schedules.get("tasks")
    if not isinstance(tasks, list) or not tasks:
        raise ValueError("memory.json schedules.tasks missing")
    statuses = schedules.get("status_values", [])
    for key in ("endpoint", "task_fields", "log_event", "log_fields"):
        if not schedules.get(key):
            raise ValueError(f"memory.json schedules.{key} missing")
    if not isinstance(statuses, list) or not statuses:
        raise ValueError("memory.json schedules.status_values missing")
    if not isinstance(status_values, list) or "complete" not in status_values:
        raise ValueError("memory.json snapshot status_values missing complete")
    if not isinstance(restore_values, list) or "validated" not in restore_values:
        raise ValueError("memory.json snapshot restore_status_values missing validated")
    if "restored" not in restore_values:
        raise ValueError("memory.json snapshot restore_status_values missing restored")
    complete_status = status_values[status_values.index("complete")]
    validated_status = restore_values[restore_values.index("validated")]
    restored_status = restore_values[restore_values.index("restored")]
    rebuild = snapshot.get("host_validation", {}).get("rebuild_entry")
    if not isinstance(rebuild, dict) or not rebuild.get("server_export_endpoint") or not rebuild.get("server_restore_endpoint"):
        raise ValueError("memory.json snapshot.host_validation.rebuild_entry missing")
    if not snapshot.get("error_codes") or not any(
        str(code).startswith("snapshot_") for code in snapshot.get("error_codes", [])
    ):
        raise ValueError("memory.json snapshot.error_codes missing snapshot_* codes")
    models = embedder.get("models")
    if not isinstance(models, list) or not models:
        raise ValueError("memory.json embedder.models missing")
    for item in models:
        for field in ("model", "tag", "dims", "identity", "hot_root_name", "max_tokens"):
            if field not in item or item[field] in ("", None, 0):
                raise ValueError(f"memory.json embedder model missing {field}")
    lines = [
        "// Generated by scripts/gen-memory-contract.py from contracts/memory.json. Do not edit.",
        "import Foundation",
        "",
        "public enum GatewayMemoryContract {",
        f"    public static let contractVersion = {contract.get('contract_version', 1)}",
        f"    public static let memorySchemaVersion = {contract['memory_schema_version']}",
        f"    public static let snapshotSchema = {json.dumps(schema)}",
        f"    public static let snapshotSchemaVersion = {version}",
        f"    public static let snapshotDir = {json.dumps(snapshot['archive_relative_dir'])}",
        f"    public static let snapshotManifestName = {json.dumps(snapshot['manifest_name'])}",
        f"    public static let snapshotShardsDir = {json.dumps(snapshot['shards_dir'])}",
        f"    public static let snapshotStatusComplete = {json.dumps(complete_status)}",
        f"    public static let snapshotRestoreValidated = {json.dumps(validated_status)}",
        f"    public static let snapshotRestoreRestored = {json.dumps(restored_status)}",
        f"    public static let snapshotFinalDir = {json.dumps(snapshot['archive_relative_dir'])}",
        f"    public static let snapshotRequiredManifestFields: [String] = {json.dumps(required_fields)}",
        f"    public static let snapshotEmbedderIdentityFields: [String] = {json.dumps(embedder_fields)}",
        f"    public static let snapshotStores: [String] = {json.dumps(store_ids)}",
        f"    public static let snapshotCollectionRequiredFields: [String] = {json.dumps(collection_fields)}",
        f"    public static let snapshotShardRequiredFields: [String] = {json.dumps(shard_fields)}",
        f"    public static let snapshotTopShardRequiredFields: [String] = {json.dumps(top_shard_fields)}",
        f"    public static let snapshotVectorConfigKinds: [String] = {json.dumps(vector_kinds)}",
        f"    public static let legacyEmbedderTag = {json.dumps(legacy_tag)}",
        f"    public static let hotCollectionBase = {json.dumps(hot_base)}",
        f"    public static let hotArchiveSuffix = {json.dumps(hot.get('archive_collection_suffix', '_archive'))}",
        f"    public static let defaultEmbedderModel = {json.dumps(default['model'])}",
        f"    public static let defaultEmbedderTag = {json.dumps(default['tag'])}",
        f"    public static let defaultEmbedderDims = {int(default['dims'])}",
        f"    public static let defaultEmbedderIdentity = {json.dumps(default['identity'])}",
        f"    public static let defaultEmbedderQueryPrefix = {json.dumps(default.get('query_prefix', ''))}",
        f"    public static let defaultEmbedderDocPrefix = {json.dumps(default.get('doc_prefix', ''))}",
        f"    public static let defaultEmbedderMaxTokens = {int(default.get('max_tokens', 512))}",
        f"    public static let schedulesEndpoint = {json.dumps(schedules['endpoint'])}",
        f"    public static let snapshotExportEndpoint = {json.dumps(rebuild['server_export_endpoint'])}",
        f"    public static let snapshotRestoreEndpoint = {json.dumps(rebuild['server_restore_endpoint'])}",
        f"    public static let scheduleTasks: [String] = {json.dumps(tasks)}",
        f"    public static let scheduleStatuses: [String] = {json.dumps(statuses)}",
        f"    public static let scheduleTaskFields: [String] = {json.dumps(schedules['task_fields'])}",
        f"    public static let scheduleLogEvent: String = {json.dumps(schedules['log_event'])}",
        f"    public static let scheduleLogFields: [String] = {json.dumps(schedules['log_fields'])}",
        "    public static let snapshotStatusValues: [String] = ["
        + ", ".join(json.dumps(item) for item in status_values)
        + "]",
        "    public static let snapshotRestoreStatusValues: [String] = ["
        + ", ".join(json.dumps(item) for item in restore_values)
        + "]",
        "    public struct EmbedderModel: Sendable, Equatable {",
        "        public let model: String",
        "        public let tag: String",
        "        public let dims: Int",
        "        public let identity: String",
        "        public let maxTokens: Int",
        "        public let hotRootName: String",
        "    }",
        "    public static let knownEmbedders: [EmbedderModel] = [",
    ]
    for item in embedder.get("models", []):
        lines.append(
            "        EmbedderModel("
            f"model: {json.dumps(item.get('model', ''))}, "
            f"tag: {json.dumps(item.get('tag', ''))}, "
            f"dims: {int(item.get('dims', 0))}, "
            f"identity: {json.dumps(item.get('identity', ''))}, "
            f"maxTokens: {int(item.get('max_tokens', 512))}, "
            f"hotRootName: {json.dumps(item.get('hot_root_name', 'mem0'))})"
            + ","
        )
    lines += [
        "    ]",
        "    public static let snapshotErrorCodes: [String] = ["
        + ", ".join(
            json.dumps(code)
            for code in snapshot["error_codes"]
            if str(code).startswith("snapshot_")
        )
        + "]",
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
        tag="memory-contract",
        contract_path=contract_path,
        output=Path(args.output),
        check=args.check,
        source_name="memory.json",
        render=render,
    )


if __name__ == "__main__":
    sys.exit(main())
