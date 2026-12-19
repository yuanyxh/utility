import Foundation
import Yams

/// Every config path the settings window edits. Container paths cover their subtree.
enum SettingsCatalog {
    static let configPaths: [String] = [
        "app.hideDockIcon",
        "app.showTerminalOnLaunch",
        "notifications.enabled",
        "runtime.selfManaged",
        "general.language",
        "general.proxyEnabled",
        "general.logMaxSize",
        "general.logBackupCount",
        "general.httpTimeout",
        "general.httpRetryCount",
        "ai.baseURL",
        "ai.apiKey",
        "ai.model",
        "ai.llmTimeout",
        "clipboard.maxDays",
        "clipboard.excludeApps",
        "clipboard.hotkey",
        "clipboard.pollInterval",
        "translation.hotkey",
        "translation.hotkeyOCR",
        "translation.sourceLang",
        "translation.targetLang",
        "translation.firstLang",
        "translation.secondLang",
        "translation.prompt",
        "stage.moveOnDragOut",
        "terminal.enabled",
        "terminal.hotkey",
        "terminal.shell",
        "terminal.workingDirectory",
        "terminal.fontSize",
        "terminal.maxSessions",
        "terminal.restoreSessions",
        "terminal.alwaysOnTop",
        "workspace.agentCli",
        "graph.enabled",
        "graph.languages",
        "search.runtime.timeoutSeconds",
        "search.runtime.parallel",
        "search.runtime.concurrency",
        "mcp.enabled",
        "mcp.port",
        "mcp.qdrantPath",
        "mcp.knowledgeBasePath",
        "mcp.noteExcludeDirs",
        "mcp.noteExtensions",
        "mcp.fastembedCacheDir",
        "mcp.embedderModel",
        "mcp.embedderIdleUnloadSeconds",
        "mcp.hotRetentionDays",
        "mcp.archiveDays",
        "mcp.memoryProtectImportance",
        "mcp.memoryMaxContentChars",
        "mcp.memoryMaxSummaries",
        "mcp.memoryMaxSummariesPerEpisode",
        "mcp.rankSignalRecency",
        "mcp.rankSignalAccess",
        "mcp.rankSignalQuality",
        "mcp.neuron.enabled",
        "mcp.neuron.build",
        "mcp.neuron.maintenance",
        "mcp.neuron.maxDepth",
        "mcp.neuron.beam",
        "mcp.neuron.activationFloor",
        "mcp.neuron.archiveDays",
        "mcp.neuron.trashDays",
        "mcp.neuron.llmPairs",
        "mcp.neuron.reviewConcurrency",
        "mcp.neuron.orphanSweep",
        "mcp.neuron.orphanLlmPairs",
        "mcp.brain.pairMode",
        "mcp.brain.sparseFloor",
        "mcp.brain.attractor",
        "mcp.brain.forgetting",
        "mcp.brain.buffer",
        "mcp.brain.replay",
        "mcp.brain.semantic",
        "mcp.summaryEnabled",
        "mcp.summaryHour",
        "mcp.excludeTags",
        "mcp.synonyms",
        "mcp.toolDefaults",
        "mcp.maxRestarts",
        "mcp.restartDelayMs",
        "modelProxy.enabled",
        "modelProxy.url",
        "modelProxy.port",
        "modelProxy.maxRestarts",
        "modelProxy.restartDelayMs",
        "modelProxy.toolOutputDedup",
        "modelProxy.responseAnnotationEnabled",
        "modelProxy.contextWarnTokens",
        "modelProxy.classifierModel",
        "modelProxy.outputFilter.enabled",
        "modelProxy.outputFilter.maxBytes",
        "modelProxy.outputFilter.formatCompress",
        "modelProxy.outputFilter.foldRepeatedLines",
        "modelProxy.outputFilter.bypassTools",
        "modelProxy.outputFilter.shellTools",
        "modelProxy.outputFilter.rules",
        "modelProxy.outputFilter.rules.command",
        "modelProxy.outputFilter.rules.subcommand",
        "modelProxy.outputFilter.rules.maxBytes",
        "modelProxy.outputFilter.rules.dropLines",
        "modelProxy.outputFilter.rules.keepLines",
        "modelProxy.providers",
        "modelProxy.providers.name",
        "modelProxy.providers.url",
        "modelProxy.providers.apiFormat",
        "modelProxy.providers.apiKey",
        "modelProxy.providers.models",
        "modelProxy.clientAccel.enabled",
        "modelProxy.clientAccel.replaceDefaults",
        "modelProxy.clientAccel.clients",
        "modelProxy.clientAccel.clients.name",
        "modelProxy.clientAccel.clients.userAgentContains",
        "modelProxy.clientAccel.clients.headerPresent",
        "modelProxy.clientText.replaceDefaults",
        "modelProxy.clientText.continuationPrefixes",
        "modelProxy.clientText.summaryPrefixes",
        "modelProxy.clientText.injectedTags",
        "rss.feeds",
        "rss.feeds.name",
        "rss.feeds.url",
        "rss.feeds.tags",
        "rss.daily.enabled",
        "rss.daily.cron",
        "rss.daily.outputDir",
        "rss.daily.markRead",
        "rss.daily.maxConcurrency",
        "rss.daily.articleMaxChars",
        "rss.daily.previewChars",
        "rss.daily.filterBatch",
        "rss.daily.summaryBatch",
        "rss.daily.maxAgeDays",
        "rss.daily.maxDigestLinks",
        "rss.daily.fetchTimeout",
        "rss.daily.llmTimeout",
        "rss.daily.filterTypes",
        "rss.daily.quality.profile",
        "rss.daily.quality.threshold",
        "rss.daily.quality.maxChars",
        "rss.daily.quality.timeout",
        "rss.daily.quality.batchSize",
        "rss.daily.quality.maxItems",
        "rss.daily.quality.onError",
        "tasks",
        "tasks.name",
        "tasks.trigger",
        "tasks.exec",
        "tasks.enabled",
        "tasks.mode",
        "prompts.templates",
    ]

    static func covers(_ path: String) -> Bool {
        configPaths.contains { entry in
            path == entry || path.hasPrefix(entry + ".") || entry.hasPrefix(path + ".")
        }
    }

    static func missingPaths(_ leafPaths: [String]) -> [String] {
        leafPaths.filter { !covers($0) }.sorted()
    }

    /// Leaf paths of a parsed YAML object; empty containers count as leaves.
    static func leafPaths(of object: Any, prefix: String = "") -> [String] {
        guard let map = object as? [String: Any] else {
            return prefix.isEmpty ? [] : [prefix]
        }
        if map.isEmpty {
            return prefix.isEmpty ? [] : [prefix]
        }
        var result: [String] = []
        for (key, value) in map {
            let path = prefix.isEmpty ? key : "\(prefix).\(key)"
            result.append(contentsOf: leafPaths(of: value, prefix: path))
        }
        return result.sorted()
    }

    static func bundledTemplate() -> Any? {
        guard
            let url = Bundle.module.url(
                forResource: "default-config", withExtension: "yaml"
            ),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        return try? Yams.load(yaml: text)
    }
}
