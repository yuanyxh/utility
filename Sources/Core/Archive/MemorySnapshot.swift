import Foundation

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
    static func validate(directory: URL, config: AppConfig) throws -> MemorySnapshotManifest {
        try validate(directory: directory, configuredModel: config.mcp?.embedderModel ?? "")
    }

    static func validate(directory: URL, configuredModel: String) throws -> MemorySnapshotManifest {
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
        let status = root["status"]?.stringValue ?? ""
        guard status == GatewayMemoryContract.snapshotStatusComplete else {
            throw ArchiveError.snapshotIncomplete("status=\(status)")
        }
        let embedder = try parseEmbedder(root["embedder"])
        try validateEmbedder(embedder, configuredModel: configuredModel)
        guard let collectionRows = root["collections"]?.arrayValue,
            collectionRows.allSatisfy({ $0.objectValue != nil })
        else {
            throw ArchiveError.snapshotInvalid("collections missing")
        }
        var collections: [MemorySnapshotCollection] = []
        var seen: Set<String> = []
        var totalPoints = 0
        var totalPayloads = 0
        var totalShards = 0
        for row in collectionRows {
            let collection = try parseCollection(
                row, directory: directory, dims: embedder.dims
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
            totalShards += collection.shards.count
            collections.append(collection)
        }
        guard root["point_count"]?.flexibleIntValue == totalPoints,
            root["payload_count"]?.flexibleIntValue == totalPayloads,
            root["shard_count"]?.flexibleIntValue == totalShards
        else {
            throw ArchiveError.snapshotPointMismatch("manifest totals do not match collections")
        }
        let rawNames = root["collection_names"]?.arrayValue ?? []
        let parsedNames = rawNames.compactMap { $0.stringValue }
        let names = parsedNames.count == rawNames.count ? parsedNames : []
        let expectedNames = collections.map { "\($0.store):\($0.name)" }
        guard Set(names) == Set(expectedNames) else {
            throw ArchiveError.snapshotPointMismatch("collection_names mismatch")
        }
        if let flat = root["shards"]?.arrayValue, flat.count != totalShards {
            throw ArchiveError.snapshotPointMismatch("flat shard list count mismatch")
        }
        return MemorySnapshotManifest(
            embedder: embedder,
            collections: collections,
            pointCount: totalPoints,
            payloadCount: totalPayloads,
            shardCount: totalShards,
        )
    }

    private static func parseEmbedder(_ value: ConfigValue?) throws -> MemorySnapshotEmbedder {
        guard let row = value?.objectValue,
            let model = row["model"]?.stringValue, !model.isEmpty,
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
    ) throws -> MemorySnapshotCollection {
        guard let row = value.objectValue else {
            throw ArchiveError.snapshotInvalid("collection fields invalid")
        }
        guard let store = row["store"]?.stringValue, store == "cold" || store == "hot",
            let name = row["name"]?.stringValue, !name.isEmpty,
            let pointCount = row["point_count"]?.flexibleIntValue, pointCount >= 0,
            let expected = row["expected_point_count"]?.flexibleIntValue, expected >= 0,
            let payloadCount = row["payload_count"]?.flexibleIntValue, payloadCount >= 0
        else {
            throw ArchiveError.snapshotInvalid("collection fields invalid")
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
            guard let shardFields = shardRow.objectValue,
                let file = shardFields["file"]?.stringValue, !file.isEmpty,
                let shardPoints = shardFields["point_count"]?.flexibleIntValue, shardPoints >= 0,
                let shardPayloads = shardFields["payload_count"]?.flexibleIntValue, shardPayloads >= 0
            else {
                throw ArchiveError.snapshotInvalid("\(store):\(name) shard fields invalid")
            }
            try validateRelative(file, directory: directory)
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
        switch kind {
        case "dense":
            guard spec["size"]?.flexibleIntValue == dims else {
                throw ArchiveError.snapshotEmbedderMismatch(
                    "dense vector size != \(dims)"
                )
            }
        case "named":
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
        case "none":
            break
        default:
            throw ArchiveError.snapshotInvalid("unknown vector_config kind \(kind)")
        }
    }

    private static func validateRelative(_ file: String, directory: URL) throws {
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
    private static let cliTimeout: TimeInterval = 600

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
        let coldRoot = ArchiveScope.qdrantRoot(config: config, configDir: configDir)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: coldRoot.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw ArchiveError.snapshotMissing(coldRoot.path)
        }
        if let error = exportViaCLI(
            target: target, coldRoot: coldRoot, config: config, configDir: configDir, log: log
        ) {
            if error.code != ProtocolConventions.ErrorCode.Memory.snapshotLocked {
                throw mapped(code: error.code, detail: error.detail)
            }
            try exportViaServer(target: target, config: config, configDir: configDir, log: log)
        } else if !gatewayCLIAvailable {
            try exportViaServer(target: target, config: config, configDir: configDir, log: log)
        }
        _ = try MemorySnapshotValidator.validate(directory: target, config: config)
        log("exported \(GatewayMemoryContract.snapshotDir)")
    }

    static func restore(
        from source: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) throws -> MemorySnapshotManifest {
        let manifest = try MemorySnapshotValidator.validate(directory: source, config: config)
        let coldRoot = ArchiveScope.qdrantRoot(config: config, configDir: configDir)
        let hot = hotPath(coldRoot: coldRoot, tag: manifest.embedder.tag)
        if let error = restoreViaCLI(
            source: source,
            coldRoot: coldRoot,
            hotRoot: hot,
            configDir: configDir,
            log: log,
        ) {
            if error.code == ProtocolConventions.ErrorCode.Memory.snapshotLocked {
                try restoreViaServer(source: source, config: config, configDir: configDir, log: log)
                return manifest
            }
            throw mapped(code: error.code, detail: error.detail)
        }
        if !gatewayCLIAvailable {
            try restoreViaServer(source: source, config: config, configDir: configDir, log: log)
        }
        return manifest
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
        _ = try restore(from: source, config: config, configDir: configDir, log: log)
        clearPending(configDir: configDir)
        return true
    }

    static var gatewayCLIAvailable: Bool {
        GatewayInstaller.isInstalled
    }

    private struct CLIError {
        let code: String
        let detail: String
    }

    private static func exportViaCLI(
        target: URL,
        coldRoot: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) -> CLIError? {
        guard gatewayCLIAvailable else { return nil }
        let tag = EmbedderSpecs.tag(for: config.mcp?.embedderModel ?? "")
        let hot = hotPath(coldRoot: coldRoot, tag: tag)
        let result = GatewayEntryRunner.runSync(
            entry: GatewayEntry.memorySnapshot,
            arguments: [
                "export",
                "--target-dir", target.path,
                "--qdrant-path", coldRoot.path,
                "--hot-path", hot.path,
            ],
            timeout: cliTimeout,
            environmentOverrides: environment(configDir: configDir),
        )
        if result.ok { return nil }
        return cliError(result)
    }

    private static func restoreViaCLI(
        source: URL,
        coldRoot: URL,
        hotRoot: URL,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) -> CLIError? {
        guard gatewayCLIAvailable else { return nil }
        let result = GatewayEntryRunner.runSync(
            entry: GatewayEntry.memorySnapshot,
            arguments: [
                "restore",
                "--source-dir", source.path,
                "--qdrant-path", coldRoot.path,
                "--hot-path", hotRoot.path,
            ],
            timeout: cliTimeout,
            environmentOverrides: environment(configDir: configDir),
        )
        if result.ok {
            log("restored memory snapshot to \(coldRoot.path)")
            return nil
        }
        return cliError(result)
    }

    private static func cliError(_ result: GatewayEntryRunResult) -> CLIError {
        let code = result.errorCode ?? "gateway_entry_failed"
        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = result.detail ?? (stderr.isEmpty ? "exit \(result.exitCode)" : stderr)
        return CLIError(code: code, detail: detail)
    }

    private static func environment(configDir: URL) -> [String: String] {
        [
            GatewayRuntimeContract.gatewayHomeEnv: configDir.path,
            GatewayRuntimeContract.gatewayCacheEnv: AppPaths.cacheDir.path,
            GatewayRuntimeContract.gatewayConfigEnv: GatewayConfigWriter.fileURL(in: configDir).path,
            "PYTHONDONTWRITEBYTECODE": "1",
        ]
    }

    private static func exportViaServer(
        target: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) throws {
        guard let port = serverPort(config: config, configDir: configDir) else {
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "Qdrant lock is held and the MCP service is not reachable"
            )
        }
        let url = HTTP.localURL(port: port, path: GatewayMemoryContract.snapshotExportEndpoint)!
        switch postJSON(
            url: url, body: .object(["target_dir": .string(target.path)]),
            timeout: cliTimeout
        ) {
        case .unreachable:
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "cannot reach MCP service on port \(port)"
            )
        case .response(let status, let json):
            if (200..<300).contains(status), json?["ok"]?.boolValue == true {
                log("exported \(GatewayMemoryContract.snapshotDir) via server")
                return
            }
            let code =
                json?[ProtocolConventions.Envelope.errorCode]?.stringValue
                ?? "snapshot_export_failed"
            let detail =
                GatewayErrorEnvelope.message(from: json ?? .null)
                ?? "HTTP \(status)"
            throw mapped(code: code, detail: detail)
        }
    }

    private static func restoreViaServer(
        source: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void,
    ) throws {
        guard let port = serverPort(config: config, configDir: configDir) else {
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "Qdrant lock is held and the MCP service is not reachable"
            )
        }
        let url = HTTP.localURL(port: port, path: GatewayMemoryContract.snapshotRestoreEndpoint)!
        switch postJSON(
            url: url, body: .object(["source_dir": .string(source.path)]),
            timeout: cliTimeout
        ) {
        case .unreachable:
            throw ArchiveError.snapshotFailed(
                ProtocolConventions.ErrorCode.Memory.snapshotLocked,
                "cannot reach MCP service on port \(port)"
            )
        case .response(let status, let json):
            if (200..<300).contains(status), json?["ok"]?.boolValue == true {
                log("restored memory snapshot via server")
                return
            }
            let code =
                json?[ProtocolConventions.Envelope.errorCode]?.stringValue
                ?? "snapshot_restore_failed"
            let detail =
                GatewayErrorEnvelope.message(from: json ?? .null)
                ?? "HTTP \(status)"
            throw mapped(code: code, detail: detail)
        }
    }

    private static func mapped(code: String, detail: String) -> ArchiveError {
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

    private static func serverPort(config: AppConfig?, configDir: URL) -> Int? {
        let state =
            configDir
            .appendingPathComponent(GatewayRuntimeContract.runtimeDir)
            .appendingPathComponent("\(GatewayRuntimeContract.mcpService).json")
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
