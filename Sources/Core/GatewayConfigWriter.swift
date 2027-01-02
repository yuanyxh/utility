import Foundation

enum GatewayConfigWriterError: Error, LocalizedError {
    case unknownSchemaPaths([String])

    var errorDescription: String? {
        switch self {
        case .unknownSchemaPaths(let paths):
            "gateway config keys outside schema: \(paths.joined(separator: ", "))"
        }
    }
}

/// Writes the gateway-native config file beside the user-facing config.
///
/// The payload is JSON, which is valid YAML; this avoids a second hand-written
/// serializer while keeping one file the gateway can parse with PyYAML.
enum GatewayConfigWriter {
    static let fileName = GatewayConfigSchema.configFile
    static let archivePath = "config/\(fileName)"

    static var fileURL: URL {
        fileURL(in: AppPaths.configDir)
    }

    static func fileURL(in configDir: URL) -> URL {
        configDir.appendingPathComponent(fileName)
    }

    static func write(_ config: AppConfig) throws {
        try write(config, to: fileURL)
    }

    static func write(_ config: AppConfig, to fileURL: URL) throws {
        let existingRoot = existing(at: fileURL)
        var root = existingRoot
        var llmPayload = root["llm"] ?? .object([:])
        if case .object(var map) = llmPayload {
            map.removeValue(forKey: "apiKey")
            map.removeValue(forKey: "baseURL")
            llmPayload = .object(map)
        }
        root["llm"] = merge(
            llmPayload,
            .object([
                "model": .string(config.ai.model),
                "timeout": .double(config.ai.llmTimeout),
            ])
        )
        root["language"] = .string(config.general.language)
        root["logging"] = merge(
            root["logging"],
            .object([
                "maxSize": .int(config.general.logMaxSize),
                "backupCount": .int(config.general.logBackupCount),
            ])
        )
        root["server"] = serverPayload(config, existing: root["server"])
        root["graph"] = graph(config.graph, existing: root["graph"])
        root["read"] = merge(
            root["read"],
            .object(["minChars": .int(config.read.minChars)])
        )
        if let search = try? ConfigValue.fromEncodable(config.search) {
            root["search"] = merge(root["search"], search)
        }
        if let mcp = config.mcp {
            root["memory"] = mergeMemory(mcp, existing: root["memory"])
            root["notes"] = merge(root["notes"], notes(mcp))
        }
        let existingPaths = Set(Self.leafPaths(existingRoot))
        let unknown = Self.leafPaths(root).filter {
            !GatewayConfigSchema.covers($0) && !existingPaths.contains($0)
        }
        if !unknown.isEmpty {
            throw GatewayConfigWriterError.unknownSchemaPaths(unknown.sorted())
        }
        try root.jsonData(pretty: true, sortedKeys: true).write(to: fileURL, options: .atomic)
    }

    static func leafPaths(_ value: ConfigValue, prefix: String = "") -> [String] {
        value.leafPaths(prefix: prefix)
    }

    private static func existing(at fileURL: URL) -> ConfigValue {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8),
            let loaded = try? ConfigValue.loadJSONOrYAML(text),
            case .object = loaded
        else { return .object([:]) }
        return loaded
    }

    static func serverPayload(
        _ config: AppConfig, existing: ConfigValue? = nil
    ) -> ConfigValue {
        var server = existing ?? .object([:])
        let mcp = config.mcp
        var mcpPayload = merge(
            existing?["mcp"],
            .object([
                "enabled": .bool(mcp?.enabled ?? false),
                "port": .int(mcp?.port ?? 0),
            ])
        )
        mcpPayload["synonyms"] = encoded(mcp?.synonyms ?? [:], fallback: .object([:]))
        mcpPayload["toolDefaults"] = encoded(
            mcp?.toolDefaults ?? [:], fallback: .object([:])
        )
        server["mcp"] = mcpPayload
        guard let proxy = config.modelProxy else {
            server["proxy"] = strippingLegacyProxyURL(
                merge(existing?["proxy"], .object(["enabled": .bool(false)]))
            )
            return server
        }
        let proxyPayload = merge(
            existing?["proxy"],
            .object([
                "enabled": .bool(proxy.enabled),
                "port": .int(proxy.port),
                "providers": encoded(proxy.providers, fallback: .array([])),
                "classifierAdapters": encoded(
                    proxy.classifierAdapters, fallback: .array([])
                ),
                "clientText": optionalEncoded(proxy.clientText),
                "toolOutputDedup": .bool(proxy.toolOutputDedup),
                "responseAnnotationEnabled": .bool(proxy.responseAnnotationEnabled),
                "strictRouting": .bool(proxy.strictRouting),
                "contextWarnTokens": .int(proxy.contextWarnTokens),
                "classifierModel": .string(proxy.classifierModel),
                "outputFilter": encoded(proxy.outputFilter, fallback: .object([:])),
                "pricing": encoded(proxy.pricing, fallback: .object([:])),
            ])
        )
        server["proxy"] = strippingLegacyProxyURL(proxyPayload)
        return server
    }

    private static func strippingLegacyProxyURL(_ payload: ConfigValue) -> ConfigValue {
        guard case .object(var map) = payload else { return payload }
        map.removeValue(forKey: "url")
        map.removeValue(forKey: "clientAccel")
        return .object(map)
    }

    static func mergeMemory(
        _ mcp: MCPConfig,
        existing: ConfigValue? = nil
    ) -> ConfigValue {
        var payload = existing ?? .object([:])
        payload["qdrantPath"] = .string(mcp.qdrantPath)
        payload["protectImportance"] = .int(mcp.memoryProtectImportance)
        payload["maxContentChars"] = .int(mcp.memoryMaxContentChars)
        payload["maxSummaries"] = .int(mcp.memoryMaxSummaries)
        payload["maxSummariesPerEpisode"] = .int(mcp.memoryMaxSummariesPerEpisode)
        payload["backup"] = merge(
            existing?["backup"],
            .object(["retentionDays": .int(mcp.backupRetentionDays)])
        )
        payload["rankSignal"] = merge(
            existing?["rankSignal"],
            .object([
                "recency": .double(mcp.rankSignalRecency),
                "access": .double(mcp.rankSignalAccess),
                "quality": .double(mcp.rankSignalQuality),
            ])
        )
        payload["neuron"] = merge(
            existing?["neuron"],
            .object([
                "enabled": .bool(mcp.neuron.enabled),
                "build": .bool(mcp.neuron.build),
                "maintenance": .bool(mcp.neuron.maintenance),
                "maxDepth": .int(mcp.neuron.maxDepth),
                "beam": .int(mcp.neuron.beam),
                "activationFloor": .double(mcp.neuron.activationFloor),
                "archiveDays": .int(mcp.neuron.archiveDays),
                "trashDays": .int(mcp.neuron.trashDays),
                "llmPairs": .int(mcp.neuron.llmPairs),
                "reviewConcurrency": .int(mcp.neuron.reviewConcurrency),
                "orphanSweep": .int(mcp.neuron.orphanSweep),
                "orphanLlmPairs": .int(mcp.neuron.orphanLlmPairs),
            ])
        )
        payload["brain"] = merge(
            existing?["brain"],
            .object([
                "pairMode": .string(mcp.brain.pairMode),
                "sparseFloor": .double(mcp.brain.sparseFloor),
                "attractor": .bool(mcp.brain.attractor),
                "forgetting": .bool(mcp.brain.forgetting),
                "buffer": .bool(mcp.brain.buffer),
                "replay": .bool(mcp.brain.replay),
                "semantic": .bool(mcp.brain.semantic),
            ])
        )
        payload["embedder"] = merge(
            existing?["embedder"],
            .object([
                "model": .string(mcp.embedderModel),
                "cacheDir": .string(mcp.fastembedCacheDir),
                "idleUnloadSeconds": .int(mcp.embedderIdleUnloadSeconds),
            ])
        )
        return payload
    }

    private static func merge(_ existing: ConfigValue?, _ updates: ConfigValue) -> ConfigValue {
        (existing ?? .object([:])).merging(updates, dynamicMapPaths: [])
    }

    private static func notes(_ mcp: MCPConfig) -> ConfigValue {
        .object([
            "dir": .string(mcp.knowledgeBasePath),
            "excludeDirs": .array(mcp.noteExcludeDirs.map { .string($0) }),
            "extensions": .array(mcp.noteExtensions.map { .string($0) }),
            "excludeTags": .array(mcp.excludeTags.map { .string($0) }),
        ])
    }

    private static func graph(
        _ graph: GraphConfig,
        existing: ConfigValue?,
    ) -> ConfigValue {
        var payload = existing ?? .object([:])
        payload["languages"] = .array(graph.languages.map { .string($0) })
        if case .object(var map) = payload,
            case .string(let value)? = map["stateDir"],
            value == GatewayGraphProtocol.stateDir
        {
            map.removeValue(forKey: "stateDir")
            payload = .object(map)
        }
        return payload
    }

    private static func encoded<T: Encodable>(
        _ value: T, fallback: ConfigValue
    ) -> ConfigValue {
        (try? ConfigValue.fromEncodable(value)) ?? fallback
    }

    private static func optionalEncoded<T: Encodable>(_ value: T?) -> ConfigValue {
        guard let value, let encoded = try? ConfigValue.fromEncodable(value) else {
            return .null
        }
        return encoded
    }
}
