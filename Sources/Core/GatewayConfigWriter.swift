import Foundation
import Yams

/// Writes the gateway-native `agent-gateway.yaml` beside the user-facing config.
///
/// The payload is JSON, which is valid YAML; this avoids a second hand-written
/// serializer while keeping one file the gateway can parse with PyYAML.
enum GatewayConfigWriter {
    static var fileURL: URL {
        AppPaths.configDir.appendingPathComponent("agent-gateway.yaml")
    }

    /// The generated file when present; the legacy `config.yaml` otherwise.
    static var activeConfigFile: URL {
        FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : AppPaths.configFile
    }

    static func write(_ config: AppConfig) throws {
        var root = existing()
        root["llm"] = merge(
            root["llm"],
            [
                "apiKey": config.ai.apiKey,
                "baseURL": config.ai.baseURL,
                "model": config.ai.model,
                "timeout": config.ai.llmTimeout,
            ],
        )
        root["language"] = config.general.language
        root["logging"] = merge(
            root["logging"],
            [
                "maxSize": config.general.logMaxSize,
                "backupCount": config.general.logBackupCount,
            ],
        )
        root["server"] = serverPayload(
            config, existing: root["server"] as? [String: Any]
        )
        root["graph"] = graph(config.graph, existing: root["graph"] as? [String: Any])
        if let search = legacySearch() {
            root["search"] = search
        }
        if let mcp = config.mcp {
            root["memory"] = mergeMemory(mcp, existing: root["memory"] as? [String: Any])
            root["notes"] = merge(root["notes"], notes(mcp))
            root["summary"] = merge(
                root["summary"],
                ["enabled": mcp.summaryEnabled, "hour": mcp.summaryHour],
            )
        }
        let data = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys],
        )
        try data.write(to: fileURL, options: .atomic)
    }

    private static func existing() -> [String: Any] {
        if let data = try? Data(contentsOf: fileURL),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return obj
        }
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8),
            let loaded = try? Yams.load(yaml: text) as? [String: Any]
        else { return [:] }
        return loaded
    }

    /// `search` is still owned by the host config; the native schema has no Swift model for it.
    private static func legacySearch() -> Any? {
        guard let text = try? String(contentsOf: AppPaths.configFile, encoding: .utf8),
            let root = try? Yams.load(yaml: text) as? [String: Any]
        else { return nil }
        return root["search"]
    }

    static func serverPayload(
        _ config: AppConfig, existing: [String: Any]? = nil
    ) -> [String: Any] {
        var server = existing ?? [:]
        let mcp = config.mcp
        var mcpPayload = merge(
            existing?["mcp"],
            [
                "enabled": mcp?.enabled ?? false,
                "port": mcp?.port ?? 0,
            ],
        )
        mcpPayload["synonyms"] = mcp?.synonyms ?? [:]
        mcpPayload["toolDefaults"] = mcp?.toolDefaults ?? [:]
        server["mcp"] = mcpPayload
        guard let proxy = config.modelProxy else {
            server["proxy"] = merge(existing?["proxy"], ["enabled": false])
            return server
        }
        server["proxy"] = merge(
            existing?["proxy"],
            [
                "enabled": proxy.enabled,
                "url": proxy.url,
                "port": proxy.port,
                "providers": object(proxy.providers) ?? [],
                "clientAccel": object(proxy.clientAccel) ?? NSNull(),
                "clientText": object(proxy.clientText) ?? NSNull(),
                "toolOutputDedup": proxy.toolOutputDedup,
                "responseAnnotationEnabled": proxy.responseAnnotationEnabled,
                "contextWarnTokens": proxy.contextWarnTokens,
                "classifierModel": proxy.classifierModel,
                "outputFilter": object(proxy.outputFilter) ?? [:],
            ],
        )
        return server
    }

    static func mergeMemory(
        _ mcp: MCPConfig,
        existing: [String: Any]? = nil
    ) -> [String: Any] {
        var payload = existing ?? [:]
        payload["qdrantPath"] = mcp.qdrantPath
        payload["protectImportance"] = mcp.memoryProtectImportance
        payload["maxContentChars"] = mcp.memoryMaxContentChars
        payload["maxSummaries"] = mcp.memoryMaxSummaries
        payload["maxSummariesPerEpisode"] = mcp.memoryMaxSummariesPerEpisode
        payload["rankSignal"] = merge(
            existing?["rankSignal"],
            [
                "recency": mcp.rankSignalRecency,
                "access": mcp.rankSignalAccess,
                "quality": mcp.rankSignalQuality,
            ])
        payload["neuron"] = merge(
            existing?["neuron"],
            [
                "enabled": mcp.neuron.enabled,
                "build": mcp.neuron.build,
                "maintenance": mcp.neuron.maintenance,
                "maxDepth": mcp.neuron.maxDepth,
                "beam": mcp.neuron.beam,
                "activationFloor": mcp.neuron.activationFloor,
                "archiveDays": mcp.neuron.archiveDays,
                "trashDays": mcp.neuron.trashDays,
                "llmPairs": mcp.neuron.llmPairs,
                "reviewConcurrency": mcp.neuron.reviewConcurrency,
                "orphanSweep": mcp.neuron.orphanSweep,
                "orphanLlmPairs": mcp.neuron.orphanLlmPairs,
            ])
        payload["brain"] = merge(
            existing?["brain"],
            [
                "pairMode": mcp.brain.pairMode,
                "sparseFloor": mcp.brain.sparseFloor,
                "attractor": mcp.brain.attractor,
                "forgetting": mcp.brain.forgetting,
                "buffer": mcp.brain.buffer,
                "replay": mcp.brain.replay,
                "semantic": mcp.brain.semantic,
            ])
        payload["embedder"] = merge(
            existing?["embedder"],
            [
                "model": mcp.embedderModel,
                "cacheDir": mcp.fastembedCacheDir,
                "idleUnloadSeconds": mcp.embedderIdleUnloadSeconds,
            ])
        return payload
    }

    private static func merge(_ existing: Any?, _ updates: [String: Any]) -> [String: Any] {
        var payload = existing as? [String: Any] ?? [:]
        for (key, value) in updates {
            if let nested = value as? [String: Any],
                let existingNested = payload[key] as? [String: Any]
            {
                payload[key] = merge(existingNested, nested)
            } else {
                payload[key] = value
            }
        }
        return payload
    }

    private static func notes(_ mcp: MCPConfig) -> [String: Any] {
        [
            "dir": mcp.knowledgeBasePath,
            "excludeDirs": mcp.noteExcludeDirs,
            "extensions": mcp.noteExtensions,
            "excludeTags": mcp.excludeTags,
        ]
    }

    private static func graph(
        _ graph: GraphConfig,
        existing: [String: Any]?,
    ) -> [String: Any] {
        var payload = existing ?? [:]
        payload["enabled"] = graph.enabled
        payload["languages"] = graph.languages
        if payload["stateDir"] == nil {
            payload["stateDir"] = ".agent-gateway"
        }
        return payload
    }

    private static func object<T: Encodable>(_ value: T) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}
