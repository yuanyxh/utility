import Foundation

private let snapshotCLITimeout: TimeInterval = 600

private func snapshotCLIEnvironment(
    configDir: URL,
    gatewayConfigFile: URL? = nil
) -> [String: String] {
    [
        GatewayRuntimeContract.gatewayHomeEnv: configDir.path,
        GatewayRuntimeContract.gatewayCacheEnv: AppPaths.cacheDir.path,
        GatewayRuntimeContract.gatewayConfigEnv:
            (gatewayConfigFile ?? GatewayConfigWriter.fileURL(in: configDir)).path,
        "PYTHONDONTWRITEBYTECODE": "1",
    ]
}

private struct SnapshotCLIError {
    let code: String
    let detail: String
}

private func snapshotCLIError(_ result: GatewayEntryRunResult) -> SnapshotCLIError {
    let code = result.errorCode ?? "gateway_entry_failed"
    let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
    let detail = result.detail ?? (stderr.isEmpty ? "exit \(result.exitCode)" : stderr)
    return SnapshotCLIError(code: code, detail: detail)
}

private func mappedSnapshotError(code: String, detail: String) -> ArchiveError {
    switch code {
    case ProtocolConventions.ErrorCode.Memory.snapshotMissingDir:
        .snapshotMissing(detail)
    case ProtocolConventions.ErrorCode.Memory.snapshotInvalidManifest:
        .snapshotInvalid(detail)
    case ProtocolConventions.ErrorCode.Memory.snapshotInvalidState,
        ProtocolConventions.ErrorCode.Memory.snapshotIncomplete,
        ProtocolConventions.ErrorCode.Memory.snapshotTimeout:
        .snapshotIncomplete(detail)
    case ProtocolConventions.ErrorCode.Memory.snapshotEmbedderMismatch:
        .snapshotEmbedderMismatch(detail)
    case ProtocolConventions.ErrorCode.Memory.snapshotPointMismatch:
        .snapshotPointMismatch(detail)
    default:
        .snapshotFailed(code, detail)
    }
}

struct MemorySnapshotEmbedder: Codable, Equatable, Sendable {
    let model: String
    let tag: String
    let dims: Int
    let identity: String
}

struct MemorySnapshotShard: Codable, Equatable, Sendable {
    let file: String
    let pointCount: Int
    let payloadCount: Int

    enum CodingKeys: String, CodingKey {
        case file
        case pointCount = "point_count"
        case payloadCount = "payload_count"
    }
}

struct MemorySnapshotCollection: Codable, Equatable, Sendable {
    let store: String
    let name: String
    let pointCount: Int
    let expectedPointCount: Int
    let payloadCount: Int
    let shards: [MemorySnapshotShard]

    enum CodingKeys: String, CodingKey {
        case store, name, shards
        case pointCount = "point_count"
        case expectedPointCount = "expected_point_count"
        case payloadCount = "payload_count"
    }
}

struct MemorySnapshotManifest: Codable, Equatable, Sendable {
    let embedder: MemorySnapshotEmbedder
    let collections: [MemorySnapshotCollection]
    let pointCount: Int
    let payloadCount: Int
    let shardCount: Int

    enum CodingKeys: String, CodingKey {
        case embedder, collections
        case pointCount = "point_count"
        case payloadCount = "payload_count"
        case shardCount = "shard_count"
    }
}

enum MemorySnapshotValidator {
    static func validate(
        directory: URL,
        config: AppConfig,
        configDir: URL? = nil,
        gatewayConfigFile: URL? = nil
    ) throws -> MemorySnapshotManifest {
        try validate(
            directory: directory,
            configuredModel: config.mcp?.embedderModel ?? "",
            configDir: configDir,
            gatewayConfigFile: gatewayConfigFile
        )
    }

    static func validate(
        directory: URL,
        configuredModel: String,
        configDir: URL? = nil,
        gatewayConfigFile: URL? = nil
    ) throws -> MemorySnapshotManifest {
        let manifest = try validateManifest(directory: directory, configuredModel: configuredModel)
        if let configDir {
            try validateViaCLI(
                directory: directory,
                configDir: configDir,
                gatewayConfigFile: gatewayConfigFile
            )
        }
        return manifest
    }

    private static func validateManifest(
        directory: URL,
        configuredModel: String
    ) throws -> MemorySnapshotManifest {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw ArchiveError.snapshotMissing(directory.path)
        }
        let manifestURL = directory.appendingPathComponent(GatewayMemoryContract.snapshotManifestName)
        guard manager.fileExists(atPath: manifestURL.path) else {
            throw ArchiveError.snapshotMissing(manifestURL.lastPathComponent)
        }
        guard let data = try? Data(contentsOf: manifestURL),
            let root = try? ConfigValue.loadJSON(data),
            root.objectValue != nil
        else {
            throw ArchiveError.snapshotInvalid("manifest.json is not a JSON object")
        }
        for field in GatewayMemoryContract.snapshotRequiredManifestFields {
            guard root[field] != nil else {
                throw ArchiveError.snapshotInvalid("manifest missing \(field)")
            }
        }
        guard root["schema"]?.stringValue == GatewayMemoryContract.snapshotSchema,
            root["schema_version"]?.flexibleIntValue == GatewayMemoryContract.snapshotSchemaVersion,
            root["contract_version"]?.flexibleIntValue == ProtocolConventions.contractVersion
        else {
            throw ArchiveError.snapshotInvalid("schema or version mismatch")
        }
        guard root["embedder"]?.objectValue != nil else {
            throw ArchiveError.snapshotInvalid("embedder must be object")
        }
        guard let status = root["status"]?.stringValue else {
            throw ArchiveError.snapshotInvalid("status must be string")
        }
        guard status == GatewayMemoryContract.snapshotStatusComplete else {
            throw ArchiveError.snapshotIncomplete("status=\(status)")
        }
        guard root["batch_size"]?.flexibleIntValue != nil else {
            throw ArchiveError.snapshotInvalid("batch_size must be int")
        }
        for field in ["point_count", "payload_count", "expected_point_count", "shard_count"] {
            guard nonNegativeInt(root[field]) != nil else {
                throw ArchiveError.snapshotInvalid("\(field) must be non-negative integer")
            }
        }
        if !isNull(root["max_points"]) {
            guard nonNegativeInt(root["max_points"]) != nil else {
                throw ArchiveError.snapshotInvalid("max_points must be null or non-negative integer")
            }
        }
        if !isNull(root["time_budget_seconds"]) {
            guard let budget = root["time_budget_seconds"]?.doubleValue,
                budget.isFinite, budget >= 0
            else {
                throw ArchiveError.snapshotInvalid(
                    "time_budget_seconds must be null or non-negative number"
                )
            }
        }
        guard let rawNames = root["collection_names"]?.arrayValue,
            rawNames.allSatisfy({ $0.stringValue != nil })
        else {
            throw ArchiveError.snapshotInvalid("collection_names must be string list")
        }
        guard root["cursor"]?.objectValue != nil else {
            throw ArchiveError.snapshotInvalid("cursor must be object")
        }
        guard let collectionRows = root["collections"]?.arrayValue,
            collectionRows.allSatisfy({ $0.objectValue != nil })
        else {
            throw ArchiveError.snapshotInvalid("collections missing")
        }
        guard let flatShards = root["shards"]?.arrayValue else {
            throw ArchiveError.snapshotInvalid("shards must be list")
        }
        for item in flatShards {
            guard let fields = item.objectValue else {
                throw ArchiveError.snapshotInvalid("invalid top shard entry")
            }
            for field in GatewayMemoryContract.snapshotTopShardRequiredFields {
                guard fields[field] != nil else {
                    throw ArchiveError.snapshotInvalid("top shard missing \(field)")
                }
            }
        }
        let embedder = try parseEmbedder(root["embedder"])
        try validateEmbedder(embedder, configuredModel: configuredModel)
        var collections: [MemorySnapshotCollection] = []
        var seen: Set<String> = []
        var seenShardFiles: Set<String> = []
        var totalPoints = 0
        var totalPayloads = 0
        var totalExpected = 0
        var totalShards = 0
        for row in collectionRows {
            let collection = try parseCollection(
                row,
                directory: directory,
                dims: embedder.dims,
                seenFiles: &seenShardFiles
            )
            let key = "\(collection.store):\(collection.name)"
            guard seen.insert(key).inserted else {
                throw ArchiveError.snapshotInvalid("duplicate collection \(key)")
            }
            if collection.pointCount != collection.expectedPointCount {
                throw ArchiveError.snapshotPointMismatch(
                    "\(key) points \(collection.pointCount) != expected \(collection.expectedPointCount)"
                )
            }
            totalPoints += collection.pointCount
            totalPayloads += collection.payloadCount
            totalExpected += collection.expectedPointCount
            totalShards += collection.shards.count
            collections.append(collection)
        }
        guard root["point_count"]?.flexibleIntValue == totalPoints,
            root["payload_count"]?.flexibleIntValue == totalPayloads,
            root["expected_point_count"]?.flexibleIntValue == totalExpected,
            root["shard_count"]?.flexibleIntValue == totalShards
        else {
            throw ArchiveError.snapshotPointMismatch("manifest totals do not match collections")
        }
        let names = rawNames.compactMap { $0.stringValue }
        let expectedNames = collections.map { "\($0.store):\($0.name)" }
        guard names == expectedNames else {
            throw ArchiveError.snapshotInvalid("collection_names mismatch")
        }
        guard flatShards == expectedFlatShards(collectionRows) else {
            throw ArchiveError.snapshotPointMismatch("manifest shard list mismatch")
        }
        if let maxPoints = root["max_points"]?.flexibleIntValue, totalPoints > maxPoints {
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotQuotaExceeded,
                "snapshot points \(totalPoints) exceed max_points \(maxPoints)"
            )
        }
        return MemorySnapshotManifest(
            embedder: embedder,
            collections: collections,
            pointCount: totalPoints,
            payloadCount: totalPayloads,
            shardCount: totalShards,
        )
    }

    private static func isNull(_ value: ConfigValue?) -> Bool {
        guard let value else { return true }
        if case .null = value { return true }
        return false
    }

    private static func nonNegativeInt(_ value: ConfigValue?) -> Int? {
        guard let number = value?.flexibleIntValue, number >= 0 else { return nil }
        return number
    }

    private static func validateViaCLI(
        directory: URL,
        configDir: URL,
        gatewayConfigFile: URL?
    ) throws {
        guard MemorySnapshotService.gatewayCLIAvailable else { return }
        let result = GatewayEntryRunner.runSync(
            entry: GatewayEntry.memorySnapshot,
            arguments: ["validate", "--source-dir", directory.path],
            timeout: snapshotCLITimeout,
            environmentOverrides: snapshotCLIEnvironment(
                configDir: configDir,
                gatewayConfigFile: gatewayConfigFile
            )
        )
        if result.ok { return }
        let error = snapshotCLIError(result)
        throw mappedSnapshotError(code: error.code, detail: error.detail)
    }

    private static func expectedFlatShards(_ collectionRows: [ConfigValue]) -> [ConfigValue] {
        var expected: [ConfigValue] = []
        for row in collectionRows {
            guard let collection = row.objectValue,
                let shards = collection["shards"]?.arrayValue
            else { continue }
            for shard in shards {
                guard let fields = shard.objectValue else { continue }
                expected.append(
                    .object([
                        "store": collection["store"] ?? .null,
                        "collection": collection["name"] ?? .null,
                        "file": fields["file"] ?? .null,
                        "point_count": fields["point_count"] ?? .null,
                        "payload_count": fields["payload_count"] ?? .null,
                        "sha256": fields["sha256"] ?? .null,
                    ])
                )
            }
        }
        return expected
    }

    private static func parseEmbedder(_ value: ConfigValue?) throws -> MemorySnapshotEmbedder {
        guard let row = value?.objectValue else {
            throw ArchiveError.snapshotInvalid("embedder fields invalid")
        }
        for field in GatewayMemoryContract.snapshotEmbedderIdentityFields {
            guard row[field] != nil else {
                throw ArchiveError.snapshotInvalid("embedder fields invalid")
            }
        }
        guard let model = row["model"]?.stringValue, !model.isEmpty,
            let tag = row["tag"]?.stringValue, !tag.isEmpty,
            let dims = row["dims"]?.flexibleIntValue, dims > 0,
            let identity = row["identity"]?.stringValue, !identity.isEmpty
        else {
            throw ArchiveError.snapshotInvalid("embedder fields invalid")
        }
        return MemorySnapshotEmbedder(model: model, tag: tag, dims: dims, identity: identity)
    }

    private static func validateEmbedder(
        _ embedder: MemorySnapshotEmbedder,
        configuredModel: String,
    ) throws {
        let trimmed = configuredModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let expectedModel =
            trimmed.isEmpty
            ? GatewayMemoryContract.defaultEmbedderModel : trimmed
        guard embedder.model == expectedModel else {
            throw ArchiveError.snapshotEmbedderMismatch(
                "model \(embedder.model) != \(expectedModel)"
            )
        }
        let spec = EmbedderSpecs.resolve(model: expectedModel)
        if let spec {
            guard embedder.tag == spec.tag, embedder.dims == spec.dims,
                embedder.identity == spec.identity
            else {
                throw ArchiveError.snapshotEmbedderMismatch(
                    "\(embedder.identity) != \(spec.identity)"
                )
            }
        } else {
            let base = "\(embedder.tag):\(embedder.dims)"
            guard embedder.identity == base || embedder.identity.hasPrefix(base + ":") else {
                throw ArchiveError.snapshotEmbedderMismatch(
                    "identity \(embedder.identity) malformed"
                )
            }
        }
    }

    private static func parseCollection(
        _ value: ConfigValue,
        directory: URL,
        dims: Int,
        seenFiles: inout Set<String>
    ) throws -> MemorySnapshotCollection {
        guard let row = value.objectValue else {
            throw ArchiveError.snapshotInvalid("collection fields invalid")
        }
        for field in GatewayMemoryContract.snapshotCollectionRequiredFields {
            guard row[field] != nil else {
                throw ArchiveError.snapshotInvalid("collection missing \(field)")
            }
        }
        guard let store = row["store"]?.stringValue,
            GatewayMemoryContract.snapshotStores.contains(store),
            let name = row["name"]?.stringValue, !name.isEmpty,
            let pointCount = row["point_count"]?.flexibleIntValue, pointCount >= 0,
            let expected = row["expected_point_count"]?.flexibleIntValue, expected >= 0,
            let payloadCount = row["payload_count"]?.flexibleIntValue, payloadCount >= 0,
            let status = row["status"]?.stringValue
        else {
            throw ArchiveError.snapshotInvalid("collection fields invalid")
        }
        guard status == GatewayMemoryContract.snapshotStatusComplete else {
            throw ArchiveError.snapshotIncomplete("\(store):\(name) status=\(status)")
        }
        try validateVectorConfig(row["vector_config"], dims: dims)
        guard let shardRows = row["shards"]?.arrayValue,
            shardRows.allSatisfy({ $0.objectValue != nil })
        else {
            throw ArchiveError.snapshotInvalid("\(store):\(name) shards missing")
        }
        var shards: [MemorySnapshotShard] = []
        var points = 0
        var payloads = 0
        for shardRow in shardRows {
            guard let shardFields = shardRow.objectValue else {
                throw ArchiveError.snapshotInvalid("\(store):\(name) shard fields invalid")
            }
            for field in GatewayMemoryContract.snapshotShardRequiredFields {
                guard shardFields[field] != nil else {
                    throw ArchiveError.snapshotInvalid("\(store):\(name) shard missing \(field)")
                }
            }
            guard let file = shardFields["file"]?.stringValue, !file.isEmpty,
                let shardPoints = shardFields["point_count"]?.flexibleIntValue, shardPoints >= 0,
                let shardPayloads = shardFields["payload_count"]?.flexibleIntValue, shardPayloads >= 0,
                let sha256 = shardFields["sha256"]?.stringValue, !sha256.isEmpty
            else {
                throw ArchiveError.snapshotInvalid("\(store):\(name) shard fields invalid")
            }
            let shardURL = try validateRelative(file, directory: directory)
            guard seenFiles.insert(shardURL.path).inserted else {
                throw ArchiveError.snapshotInvalid("shard file reused: \(file)")
            }
            shards.append(
                MemorySnapshotShard(
                    file: file, pointCount: shardPoints, payloadCount: shardPayloads
                ))
            points += shardPoints
            payloads += shardPayloads
        }
        guard points == pointCount, payloads == payloadCount else {
            throw ArchiveError.snapshotPointMismatch(
                "\(store):\(name) shard totals do not match collection"
            )
        }
        return MemorySnapshotCollection(
            store: store,
            name: name,
            pointCount: pointCount,
            expectedPointCount: expected,
            payloadCount: payloadCount,
            shards: shards,
        )
    }

    private static func validateVectorConfig(_ value: ConfigValue?, dims: Int) throws {
        guard let spec = value?.objectValue, let kind = spec["kind"]?.stringValue else {
            throw ArchiveError.snapshotInvalid("vector_config missing")
        }
        guard GatewayMemoryContract.snapshotVectorConfigKinds.contains(kind) else {
            throw ArchiveError.snapshotInvalid("unknown vector_config kind \(kind)")
        }
        if kind == "dense" {
            guard spec["size"]?.flexibleIntValue == dims else {
                throw ArchiveError.snapshotEmbedderMismatch(
                    "dense vector size != \(dims)"
                )
            }
        } else if kind == "named" {
            guard let vectors = spec["vectors"]?.objectValue, !vectors.isEmpty else {
                throw ArchiveError.snapshotInvalid("named vectors missing")
            }
            for (_, item) in vectors {
                guard let entry = item.objectValue,
                    entry["size"]?.flexibleIntValue == dims
                else {
                    throw ArchiveError.snapshotEmbedderMismatch(
                        "named vector size != \(dims)"
                    )
                }
            }
        }
    }

    private static func validateRelative(_ file: String, directory: URL) throws -> URL {
        guard !file.hasPrefix("/"), !file.contains("\\") else {
            throw ArchiveError.snapshotInvalid("unsafe shard path \(file)")
        }
        let components = file.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ArchiveError.snapshotInvalid("unsafe shard path \(file)")
        }
        let shardURL = directory.appendingPathComponent(file).standardizedFileURL
        let root = directory.standardizedFileURL.path
        guard shardURL.path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else {
            throw ArchiveError.snapshotInvalid("unsafe shard path \(file)")
        }
        guard FileManager.default.fileExists(atPath: shardURL.path) else {
            throw ArchiveError.snapshotMissing(file)
        }
        return shardURL
    }

}

struct EmbedderSpec: Equatable {
    let model: String
    let tag: String
    let dims: Int
    let identity: String
}

enum EmbedderSpecs {
    static func resolve(model: String) -> EmbedderSpec? {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.isEmpty ? GatewayMemoryContract.defaultEmbedderModel : trimmed
        guard let item = GatewayMemoryContract.knownEmbedders.first(where: { $0.model == key })
        else { return nil }
        return EmbedderSpec(
            model: item.model,
            tag: item.tag,
            dims: item.dims,
            identity: item.identity,
        )
    }

    static func tag(for model: String) -> String {
        if let spec = resolve(model: model) { return spec.tag }
        let base = model.split(separator: "/").last.map(String.init) ?? model
        let cleaned = base.lowercased().filter { $0.isLetter || $0.isNumber }
        return String(cleaned.prefix(16))
    }
}

enum MemorySnapshotService {
    static let pendingMarkerName = ".memory-snapshot-pending"

    static func snapshotDirectory(configDir: URL) -> URL {
        configDir.appendingPathComponent(GatewayMemoryContract.snapshotDir, isDirectory: true)
    }

    static func hotPath(coldRoot: URL, tag: String) -> URL {
        let name =
            GatewayMemoryContract.knownEmbedders.first { $0.tag == tag }?.hotRootName
            ?? (tag == GatewayMemoryContract.legacyEmbedderTag
                ? GatewayMemoryContract.hotCollectionBase
                : "\(GatewayMemoryContract.hotCollectionBase)_\(tag)")
        return coldRoot.appendingPathComponent(name, isDirectory: true)
    }

    static func export(
        to target: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) throws {
        if try StorageAdminClient.isEnterprise(config: config, configDir: configDir) {
            try StorageAdminClient.exportSnapshot(
                to: target, config: config, configDir: configDir, log: log
            )
            return
        }
        let coldRoot = ArchiveScope.qdrantRoot(config: config, configDir: configDir)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: coldRoot.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw ArchiveError.snapshotMissing(coldRoot.path)
        }
        let hot = hotPath(
            coldRoot: coldRoot,
            tag: EmbedderSpecs.tag(for: config.mcp?.embedderModel ?? "")
        )
        let cliError = runSnapshotCLI(
            "export",
            directoryFlag: "--target-dir",
            directory: target,
            coldRoot: coldRoot,
            hotRoot: hot,
            configDir: configDir,
            log: log
        )
        if let cliError, cliError.code != ProtocolConventions.ErrorCode.Memory.snapshotLocked {
            throw mappedSnapshotError(code: cliError.code, detail: cliError.detail)
        }
        if cliError != nil || !gatewayCLIAvailable {
            try postSnapshotServer(
                endpoint: GatewayMemoryContract.snapshotExportEndpoint,
                bodyKey: "target_dir",
                directory: target,
                config: config,
                configDir: configDir,
                log: log,
                successLog: "exported \(GatewayMemoryContract.snapshotDir) via server",
                failureCode: "snapshot_export_failed"
            )
        }
        _ = try MemorySnapshotValidator.validate(
            directory: target, config: config, configDir: configDir
        )
        log("exported \(GatewayMemoryContract.snapshotDir)")
    }

    static func restore(
        from source: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) throws {
        if try StorageAdminClient.isEnterprise(config: config, configDir: configDir) {
            try StorageAdminClient.restoreSnapshot(
                from: source, config: config, configDir: configDir, log: log
            )
            return
        }
        let manifest = try MemorySnapshotValidator.validate(
            directory: source, config: config, configDir: configDir
        )
        let coldRoot = ArchiveScope.qdrantRoot(config: config, configDir: configDir)
        let hot = hotPath(coldRoot: coldRoot, tag: manifest.embedder.tag)
        let cliError = runSnapshotCLI(
            "restore",
            directoryFlag: "--source-dir",
            directory: source,
            coldRoot: coldRoot,
            hotRoot: hot,
            configDir: configDir,
            log: log,
            successLog: "restored memory snapshot to \(coldRoot.path)"
        )
        if let cliError, cliError.code != ProtocolConventions.ErrorCode.Memory.snapshotLocked {
            throw mappedSnapshotError(code: cliError.code, detail: cliError.detail)
        }
        if cliError != nil || !gatewayCLIAvailable {
            try postSnapshotServer(
                endpoint: GatewayMemoryContract.snapshotRestoreEndpoint,
                bodyKey: "source_dir",
                directory: source,
                config: config,
                configDir: configDir,
                log: log,
                successLog: "restored memory snapshot via server",
                failureCode: "snapshot_restore_failed"
            )
        }
    }

    static func markPending(configDir: URL) {
        let url = configDir.appendingPathComponent(pendingMarkerName)
        try? Data("pending\n".utf8).write(to: url, options: .atomic)
    }

    static func hasPending(configDir: URL) -> Bool {
        FileManager.default.fileExists(
            atPath: configDir.appendingPathComponent(pendingMarkerName).path
        )
    }

    static func clearPending(configDir: URL) {
        let url = configDir.appendingPathComponent(pendingMarkerName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    static func restorePendingIfNeeded(
        configDir: URL,
        config: AppConfig,
        log: @escaping (String) -> Void,
    ) throws -> Bool {
        guard hasPending(configDir: configDir), gatewayCLIAvailable else { return false }
        let source = snapshotDirectory(configDir: configDir)
        try restore(from: source, config: config, configDir: configDir, log: log)
        clearPending(configDir: configDir)
        return true
    }

    static var gatewayCLIAvailable: Bool {
        GatewayInstaller.isInstalled
    }

    private static func runSnapshotCLI(
        _ command: String,
        directoryFlag: String,
        directory: URL,
        coldRoot: URL,
        hotRoot: URL,
        configDir: URL,
        log: @escaping (String) -> Void,
        successLog: String? = nil,
    ) -> SnapshotCLIError? {
        guard gatewayCLIAvailable else { return nil }
        let result = GatewayEntryRunner.runSync(
            entry: GatewayEntry.memorySnapshot,
            arguments: [
                command,
                directoryFlag, directory.path,
                "--qdrant-path", coldRoot.path,
                "--hot-path", hotRoot.path,
            ],
            timeout: snapshotCLITimeout,
            environmentOverrides: snapshotCLIEnvironment(configDir: configDir),
        )
        if result.ok {
            if let successLog { log(successLog) }
            return nil
        }
        return snapshotCLIError(result)
    }

    private static func postSnapshotServer(
        endpoint: String,
        bodyKey: String,
        directory: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
        successLog: String,
        failureCode: String
    ) throws {
        guard let port = serverPort(config: config, configDir: configDir) else {
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "Qdrant lock is held and the MCP service is not reachable"
            )
        }
        let url = HTTP.localURL(port: port, path: endpoint)!
        switch postJSON(
            url: url, body: .object([bodyKey: .string(directory.path)]),
            timeout: snapshotCLITimeout
        ) {
        case .unreachable:
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "cannot reach MCP service on port \(port)"
            )
        case .response(let status, let json):
            if (200..<300).contains(status), json?["ok"]?.boolValue == true {
                log(successLog)
                return
            }
            let code =
                json?[ProtocolConventions.Envelope.errorCode]?.stringValue
                ?? failureCode
            let detail =
                GatewayErrorEnvelope.message(from: json ?? .null)
                ?? "HTTP \(status)"
            throw mappedSnapshotError(code: code, detail: detail)
        }
    }

    static func serverPort(config: AppConfig?, configDir: URL) -> Int? {
        let state =
            configDir
            .appendingPathComponent(GatewayRuntimeContract.runtimeDir)
            .appendingPathComponent("\(GatewayRuntimeContract.gatewayEdgeService).json")
        if let data = try? Data(contentsOf: state),
            let object = try? ConfigValue.loadJSON(data),
            let port = object[GatewayRuntimeContract.statePortField]?.flexibleIntValue,
            port > 0
        {
            return port
        }
        if let configured = config?.mcp?.port, configured > 0 { return configured }
        return nil
    }

    private enum ServerResult {
        case unreachable
        case response(Int, ConfigValue?)
    }

    private final class ResponseBox: @unchecked Sendable {
        var result: ServerResult = .unreachable
    }

    private static func postJSON(
        url: URL, body: ConfigValue, timeout: TimeInterval
    ) -> ServerResult {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? body.jsonData(pretty: false, sortedKeys: true)
        request.timeoutInterval = timeout
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        session.dataTask(with: request) { data, urlResponse, error in
            defer { semaphore.signal() }
            guard error == nil, let http = urlResponse as? HTTPURLResponse else { return }
            var json: ConfigValue?
            if let data {
                json = try? ConfigValue.loadJSON(data)
            }
            box.result = .response(http.statusCode, json)
        }.resume()
        _ = semaphore.wait(timeout: .now() + timeout + 2)
        return box.result
    }
}
