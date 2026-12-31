import AppKit
import ArgumentParser
import Foundation
import SwiftUI
import Yams

/// `utility settings-check [--coverage] [--roundtrip]`
struct SettingsCheckCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "settings-check",
        abstract: L10n.CLI.settingsCheckAbstract,
    )

    @Flag(
        name: .customLong("coverage"),
        help: ArgumentHelp(L10n.CLI.settingsCheckCoverageHelp),
    )
    var coverage = false

    @Flag(
        name: .customLong("roundtrip"),
        help: ArgumentHelp(L10n.CLI.settingsCheckRoundtripHelp),
    )
    var roundtrip = false

    @Option(
        name: .customLong("render"),
        help: ArgumentHelp(L10n.CLI.settingsCheckRenderHelp),
    )
    var renderDir: String?

    func run() throws {
        guard coverage || roundtrip || renderDir != nil else { throw CleanExit.helpRequest() }
        try MainActor.assumeIsolated {
            if coverage { try runCoverage() }
            if roundtrip { try runRoundtrip() }
            if let renderDir { try runRender(to: URL(fileURLWithPath: renderDir)) }
        }
    }

    @MainActor
    private func runRender(to directory: URL) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = SettingsModel(config: ConfigManager.shared.config)
        var rendered = 0
        for category in SettingsCategory.allCases {
            try renderView(
                SettingsView(model: model, initialCategory: category),
                name: category.rawValue,
                to: directory,
            )
            rendered += 1
        }
        for subpage in SettingsSubpage.renderable {
            try renderView(
                SettingsView(
                    model: model,
                    initialCategory: subpage.category,
                    initialSubpage: subpage,
                ),
                name: subpage.slug,
                to: directory,
            )
            rendered += 1
        }
        print("render: \(rendered) pages -> \(directory.path)")
    }

    @MainActor
    private func renderView<Content: View>(
        _ view: Content,
        name: String,
        to directory: URL,
    ) throws {
        let hosting = NSHostingView(rootView: view)
        let frame = NSRect(x: 0, y: 0, width: 1040, height: 720)
        hosting.frame = frame
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
        )
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw ValidationError("cannot allocate bitmap for \(name)")
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw ValidationError("cannot encode PNG for \(name)")
        }
        let file = directory.appendingPathComponent("\(name).png")
        try png.write(to: file)
        window.orderOut(nil)
    }

    @MainActor
    private func runCoverage() throws {
        guard let template = SettingsCatalog.bundledTemplate() else {
            throw ValidationError("bundled default-config.yaml is missing")
        }
        let leaves = SettingsCatalog.leafPaths(of: template)
        let missing = SettingsCatalog.missingPaths(leaves)
        for path in missing { print("missing \(path)") }
        print("coverage: \(leaves.count - missing.count)/\(leaves.count)")
        guard missing.isEmpty else { throw ExitCode.failure }
    }

    static func isIsolatedHome(current: String, real: String) -> Bool {
        URL(fileURLWithPath: current).standardizedFileURL.path
            != URL(fileURLWithPath: real).standardizedFileURL.path
    }

    private static func assertIsolatedHome() throws {
        guard let passwd = getpwuid(getuid()), let dir = passwd.pointee.pw_dir else {
            throw ValidationError("cannot resolve the real home directory")
        }
        guard isIsolatedHome(current: NSHomeDirectory(), real: String(cString: dir)) else {
            throw ValidationError(
                "roundtrip requires an isolated HOME/CFFIXED_USER_HOME; refusing to touch the real config"
            )
        }
    }

    @MainActor
    private func runRoundtrip() throws {
        try Self.assertIsolatedHome()
        let file = AppPaths.configFile
        var root = try ConfigValue.loadYAML(try String(contentsOf: file, encoding: .utf8))
        var search = root["search"] ?? .object([:])
        var runtime = search["runtime"] ?? .object([:])
        runtime["legacyExtra"] = .string("keep")
        search["runtime"] = runtime
        root["search"] = search
        var rss = root["rss"] ?? .object([:])
        var daily = rss["daily"] ?? .object([:])
        var quality = daily["quality"] ?? .object([:])
        quality["mode"] = .string("replace")
        quality["legacyExtra"] = .string("keep")
        daily["quality"] = quality
        rss["daily"] = daily
        root["rss"] = rss
        var mcp = root["mcp"] ?? .object([:])
        mcp["synonyms"] = .object(["old": .string("gone")])
        root["mcp"] = mcp
        root["settingsCheckUnknown"] = .object(["keep": .bool(true)])
        let original = ConfigManager.decimalized(
            try root.yamlString(sortedKeys: true)
        )
        try original.write(to: file, atomically: true, encoding: .utf8)
        try ConfigManager.shared.load()

        let model = SettingsModel(config: ConfigManager.shared.config)
        let expected = SettingsCheckSample.apply(to: model)
        SettingsCheckSample.cleanRows(on: model)

        let errors = model.validate()
        guard errors.isEmpty else {
            throw ValidationError("unexpected validation errors: \(errors.joined(separator: "; "))")
        }
        let expectedConfig = model.config
        model.save()
        guard model.status == .saved else {
            throw ValidationError("save failed: \(model.status)")
        }

        let savedText = try String(contentsOf: file, encoding: .utf8)
        let savedRoot = try ConfigValue.loadYAML(savedText)
        let backup = file.appendingPathExtension("bak")
        guard FileManager.default.fileExists(atPath: backup.path),
            try String(contentsOf: backup, encoding: .utf8) == original
        else {
            throw ValidationError("backup file missing or does not match previous config")
        }
        guard
            savedRoot["settingsCheckUnknown"]?["keep"] == .bool(true),
            savedRoot["search"]?["runtime"]?["legacyExtra"] == .string("keep"),
            savedRoot["rss"]?["daily"]?["quality"]?["mode"] == .string("replace"),
            savedRoot["rss"]?["daily"]?["quality"]?["legacyExtra"] == .string("keep"),
            savedRoot["mcp"]?["synonyms"]?["old"] == nil,
            savedRoot["mcp"]?["synonyms"]?["部署"] == .string("deploy")
        else {
            throw ValidationError("unknown keys were not preserved or map deletion was lost")
        }
        for path in SettingsCatalog.configPaths
        where !SettingsCheckSample.hasPath(path, in: savedRoot) {
            throw ValidationError("saved config lost key: \(path)")
        }

        let decoded = try YAMLDecoder().decode(AppConfig.self, from: Data(savedText.utf8))
        try SettingsCheckSample.verify(decoded, expected: expected)
        let expectedYAML = try YAMLEncoder().encode(expectedConfig)
        let decodedYAML = try YAMLEncoder().encode(decoded)
        guard expectedYAML == decodedYAML else {
            throw ValidationError("persisted config differs from settings edits")
        }

        let gatewayFile = GatewayConfigWriter.fileURL
        let gatewayText = try String(contentsOf: gatewayFile, encoding: .utf8)
        let gateway = try ConfigValue.loadJSONOrYAML(gatewayText)
        guard gateway["search"]?["runtime"]?["timeoutSeconds"] == .double(9.5),
            gateway["search"]?["runtime"]?["parallel"] == .bool(true),
            gateway["search"]?["runtime"]?["concurrency"] == .int(2)
        else {
            throw ValidationError("search settings missing in \(GatewayConfigWriter.fileName)")
        }
        guard gateway["llm"]?["model"] == .string("test-model"),
            gateway["server"]?["proxy"]?["enabled"] == .bool(true),
            gateway["server"]?["proxy"]?["classifierAdapters"]?.arrayValue?.first?["id"]
                == .string("test-adapter"),
            gateway["server"]?["proxy"]?["providers"]?.arrayValue?.first?["aliases"]?[
                "alias"
            ] == .string("m2"),
            gateway["server"]?["proxy"]?["strictRouting"] == .bool(true),
            gateway["server"]?["proxy"]?["pricing"]?["currencySymbol"]
                == .string(expected.currencySymbol),
            gateway["server"]?["proxy"]?["pricing"]?["models"]?.arrayValue?.first?[
                "provider"
            ] == .string(expected.providerName),
            gateway["server"]?["proxy"]?["pricing"]?["models"]?.arrayValue?.first?["model"]
                == .string(expected.priceModel),
            gateway["server"]?["proxy"]?["pricing"]?["models"]?.arrayValue?.first?["formula"]
                == .string(expected.priceFormula),
            gateway["memory"]?["neuron"]?["maxDepth"] == .int(4)
        else {
            throw ValidationError("mutated values missing in \(GatewayConfigWriter.fileName)")
        }

        let beforeInvalid = savedText
        model.config.clipboard.pollInterval = 99
        model.save()
        guard case .failed = model.status else {
            throw ValidationError("invalid value was accepted")
        }
        guard try String(contentsOf: file, encoding: .utf8) == beforeInvalid else {
            throw ValidationError("invalid save modified the config file")
        }
        print("roundtrip: ok")
    }
}

/// Mutations across every config section used by the round-trip check.
enum SettingsCheckSample {
    struct Expected {
        var appHideDock = true
        var clipboardHotkey = "cmd+shift+v"
        var searchTimeout = 9.5
        var feedName = "check-feed"
        var taskName = "settings-check"
        var neuronDepth = 4
        var providerName = "p1"
        var classifierModel = "classifier-model"
        var adapterId = "test-adapter"
        var adapterName = "Test Adapter"
        var adapterThreshold = 60
        var currencySymbol = "$"
        var priceModel = "priced-model"
        var priceFormula = "input_tokens * 2 / 1000000"
        var qualityThreshold = 70
    }

    @MainActor
    static func apply(to model: SettingsModel) -> Expected {
        let expected = Expected()
        model.config.app.hideDockIcon = expected.appHideDock
        model.config.app.showTerminalOnLaunch = false
        model.config.notifications.enabled = false
        model.config.general.language = "zh"
        model.config.general.proxyEnabled = true
        model.config.general.logMaxSize = 2048
        model.config.general.logBackupCount = 1
        model.config.ai.model = "test-model"
        model.config.ai.llmTimeout = 42
        model.config.clipboard.maxDays = 4
        model.config.clipboard.pollInterval = 0.5
        model.config.clipboard.hotkey = expected.clipboardHotkey
        model.config.clipboard.excludeApps = ["TestApp", ""]
        model.config.translation.hotkey = "option+t"
        model.config.translation.hotkeyOCR = "option+o"
        model.config.translation.sourceLang = "zh"
        model.config.translation.targetLang = "en"
        model.config.translation.firstLang = "zh"
        model.config.translation.secondLang = "en"
        model.config.stage.moveOnDragOut = true
        model.config.terminal.enabled = true
        model.config.terminal.hotkey = "option+space"
        model.config.terminal.shell = "/bin/zsh"
        model.config.terminal.workingDirectory = "/tmp"
        model.config.terminal.fontSize = 14
        model.config.terminal.maxSessions = 5
        model.config.terminal.restoreSessions = false
        model.config.terminal.alwaysOnTop = true
        model.config.workspace.agentCli = "/bin/echo hi"
        model.config.graph.enabled = false
        model.config.graph.languages = ["swift", "python"]
        model.config.search.runtime.timeoutSeconds = expected.searchTimeout
        model.config.search.runtime.parallel = true
        model.config.search.runtime.concurrency = 2

        model.mcpBinding(\.enabled).wrappedValue = true
        model.mcpBinding(\.port).wrappedValue = 19123
        model.mcpBinding(\.qdrantPath).wrappedValue = "/tmp/qdrant"
        model.mcpBinding(\.knowledgeBasePath).wrappedValue = "/tmp/notes"
        model.mcpBinding(\.noteExcludeDirs).wrappedValue = ["Private", ""]
        model.mcpBinding(\.noteExtensions).wrappedValue = ["md"]
        model.mcpBinding(\.fastembedCacheDir).wrappedValue = "/tmp/fastembed"
        model.mcpBinding(\.embedderModel).wrappedValue = "embed-model"
        model.mcpBinding(\.embedderIdleUnloadSeconds).wrappedValue = 30
        model.mcpBinding(\.memoryProtectImportance).wrappedValue = 8
        model.mcpBinding(\.memoryMaxContentChars).wrappedValue = 500
        model.mcpBinding(\.memoryMaxSummaries).wrappedValue = 20
        model.mcpBinding(\.memoryMaxSummariesPerEpisode).wrappedValue = 5
        model.mcpBinding(\.rankSignalRecency).wrappedValue = 0.1
        model.mcpBinding(\.rankSignalAccess).wrappedValue = 0.2
        model.mcpBinding(\.rankSignalQuality).wrappedValue = 0.3
        model.mcpBinding(\.backupRetentionDays).wrappedValue = 7
        model.mcpBinding(\.neuron.enabled).wrappedValue = true
        model.mcpBinding(\.neuron.build).wrappedValue = false
        model.mcpBinding(\.neuron.maintenance).wrappedValue = false
        model.mcpBinding(\.neuron.maxDepth).wrappedValue = expected.neuronDepth
        model.mcpBinding(\.neuron.beam).wrappedValue = 8
        model.mcpBinding(\.neuron.activationFloor).wrappedValue = 0.25
        model.mcpBinding(\.neuron.archiveDays).wrappedValue = 30
        model.mcpBinding(\.neuron.trashDays).wrappedValue = 10
        model.mcpBinding(\.neuron.llmPairs).wrappedValue = 20
        model.mcpBinding(\.neuron.reviewConcurrency).wrappedValue = 4
        model.mcpBinding(\.neuron.orphanSweep).wrappedValue = 50
        model.mcpBinding(\.neuron.orphanLlmPairs).wrappedValue = 10
        model.mcpBinding(\.brain.pairMode).wrappedValue = "v2"
        model.mcpBinding(\.brain.sparseFloor).wrappedValue = 0.2
        model.mcpBinding(\.brain.attractor).wrappedValue = false
        model.mcpBinding(\.brain.forgetting).wrappedValue = false
        model.mcpBinding(\.brain.buffer).wrappedValue = false
        model.mcpBinding(\.brain.replay).wrappedValue = false
        model.mcpBinding(\.brain.semantic).wrappedValue = false
        model.mcpBinding(\.summaryEnabled).wrappedValue = false
        model.mcpBinding(\.summaryHour).wrappedValue = 6
        model.mcpBinding(\.excludeTags).wrappedValue = ["consolidated", ""]
        model.mcpBinding(\.synonyms).wrappedValue = ["部署": "deploy"]
        model.mcpBinding(\.toolDefaults).wrappedValue = ["recall": ["limit": 3]]
        model.mcpBinding(\.maxRestarts).wrappedValue = 2
        model.mcpBinding(\.restartDelayMs).wrappedValue = 1000

        model.proxyBinding(\.enabled).wrappedValue = true
        model.proxyBinding(\.port).wrappedValue = 8614
        model.proxyBinding(\.maxRestarts).wrappedValue = 2
        model.proxyBinding(\.restartDelayMs).wrappedValue = 1500
        model.proxyBinding(\.toolOutputDedup).wrappedValue = false
        model.proxyBinding(\.responseAnnotationEnabled).wrappedValue = false
        model.proxyBinding(\.strictRouting).wrappedValue = true
        model.proxyBinding(\.contextWarnTokens).wrappedValue = 12345
        model.proxyBinding(\.classifierModel).wrappedValue = expected.classifierModel
        model.proxyBinding(\.outputFilter.enabled).wrappedValue = false
        model.proxyBinding(\.outputFilter.maxBytes).wrappedValue = 4096
        model.proxyBinding(\.outputFilter.formatCompress).wrappedValue = false
        model.proxyBinding(\.outputFilter.foldRepeatedLines).wrappedValue = true
        model.proxyBinding(\.outputFilter.bypassTools).wrappedValue = ["Read", ""]
        model.proxyBinding(\.outputFilter.shellTools).wrappedValue = ["Bash"]
        var rule = OutputFilterRule()
        rule.command = "npm"
        rule.subcommand = "install"
        rule.maxBytes = 2048
        rule.dropLines = ["^npm warn", ""]
        rule.keepLines = ["^ERR"]
        model.proxyBinding(\.outputFilter.rules).wrappedValue = [rule]
        var provider = ProviderConfig()
        provider.name = expected.providerName
        provider.url = "https://provider.invalid"
        provider.apiFormat = .openai
        provider.apiKey = "provider-key"
        provider.models = ["m1", "m2", ""]
        provider.aliases = ["alias": "m2"]
        model.proxyBinding(\.providers).wrappedValue = [provider]
        model.proxyBinding(\.pricing.currencySymbol).wrappedValue = expected.currencySymbol
        var priceRule = ModelPriceRule()
        priceRule.provider = expected.providerName
        priceRule.model = expected.priceModel
        priceRule.formula = expected.priceFormula
        model.proxyBinding(\.pricing.models).wrappedValue = [priceRule]
        var client = ClientMatcherConfig()
        client.name = "test-client"
        client.userAgentContains = ["test-agent"]
        client.headerPresent = ["x-test-header"]
        var adapter = ClassifierAdapterConfig()
        adapter.id = expected.adapterId
        adapter.name = expected.adapterName
        adapter.builtin = false
        adapter.enabled = false
        adapter.apiFormat = .openai
        adapter.clients = [client]
        adapter.request.rewritePrompt = false
        adapter.request.localOnly = true
        adapter.request.minMaxTokens = 128
        adapter.request.temperature = 0.3
        adapter.request.maxMessages = 3
        adapter.extract.skipKeys = ["user", "system"]
        adapter.response.severityTag = "risk"
        adapter.response.threshold = expected.adapterThreshold
        adapter.response.passStopReasons = ["stop"]
        adapter.response.categoryPattern = "[A-Za-z ]+"
        adapter.rewriteInstruction = "Classify the action."
        model.proxyBinding(\.classifierAdapters).wrappedValue = [adapter]
        model.proxyClientTextBinding(\.continuationPrefixes).wrappedValue = ["Continue:", ""]
        model.proxyClientTextBinding(\.summaryPrefixes).wrappedValue = ["Summary:"]
        model.proxyClientTextBinding(\.injectedTags).wrappedValue = ["<tag>", ""]

        model.config.rss.feeds = [
            RSSFeedConfig(name: expected.feedName, url: "https://feed.invalid/rss", tags: ["tech", ""])
        ]
        model.config.rss.daily.enabled = true
        model.config.rss.daily.cron = "0 11 * * *"
        model.config.rss.daily.outputDir = "/tmp/rss"
        model.config.rss.daily.markRead = false
        model.config.rss.daily.maxConcurrency = 3
        model.config.rss.daily.articleMaxChars = 5000
        model.config.rss.daily.previewChars = 300
        model.config.rss.daily.filterBatch = 10
        model.config.rss.daily.summaryBatch = 2
        model.config.rss.daily.maxAgeDays = 3
        model.config.rss.daily.maxDigestLinks = 5
        model.config.rss.daily.fetchTimeout = 10
        model.config.rss.daily.llmTimeout = 60
        model.config.rss.daily.filterTypes = ["advertisement", ""]
        model.config.rss.daily.quality.profile = "default"
        model.config.rss.daily.quality.threshold = expected.qualityThreshold
        model.config.rss.daily.quality.maxChars = 8000
        model.config.rss.daily.quality.timeout = 90
        model.config.rss.daily.quality.batchSize = 10
        model.config.rss.daily.quality.maxItems = 50
        model.config.rss.daily.quality.onError = "filter"
        model.config.tasks = [
            TaskConfig(
                name: expected.taskName,
                trigger: "0 2 * * *",
                exec: .sh("echo check"),
                enabled: false,
                mode: .cron,
            )
        ]
        return expected
    }

    @MainActor
    static func cleanRows(on model: SettingsModel) {
        SettingsModel.clean(&model.config)
    }

    static func hasPath(_ path: String, in root: ConfigValue) -> Bool {
        containsPath(path.split(separator: ".").map(String.init), in: root)
    }

    private static func containsPath(_ parts: [String], in value: ConfigValue) -> Bool {
        guard let first = parts.first else { return true }
        switch value {
        case .object(let map):
            guard let next = map[first] else { return false }
            return containsPath(Array(parts.dropFirst()), in: next)
        case .array(let list):
            return !list.isEmpty && list.allSatisfy { containsPath(parts, in: $0) }
        default:
            return false
        }
    }

    static func verify(_ config: AppConfig, expected: Expected) throws {
        guard config.app.hideDockIcon == expected.appHideDock,
            config.clipboard.hotkey == expected.clipboardHotkey,
            config.search.runtime.timeoutSeconds == expected.searchTimeout,
            config.search.runtime.parallel == true,
            config.search.runtime.concurrency == 2,
            config.rss.feeds.count == 1,
            config.rss.feeds.first?.name == expected.feedName,
            config.rss.feeds.first?.tags == ["tech"],
            config.tasks.count == 1,
            config.tasks.first?.name == expected.taskName,
            config.tasks.first?.exec.typeName == "sh",
            config.mcp?.neuron.maxDepth == expected.neuronDepth,
            config.mcp?.excludeTags == ["consolidated"],
            config.mcp?.synonyms == ["部署": "deploy"],
            config.mcp?.toolDefaults == ["recall": ["limit": 3]],
            config.mcp?.noteExcludeDirs == ["Private"],
            config.modelProxy?.classifierModel == expected.classifierModel,
            config.modelProxy?.strictRouting == true,
            config.modelProxy?.classifierAdapters.count == 1,
            config.modelProxy?.classifierAdapters.first?.id == expected.adapterId,
            config.modelProxy?.classifierAdapters.first?.name == expected.adapterName,
            config.modelProxy?.classifierAdapters.first?.enabled == false,
            config.modelProxy?.classifierAdapters.first?.apiFormat == .openai,
            config.modelProxy?.classifierAdapters.first?.clients.first?.name == "test-client",
            config.modelProxy?.classifierAdapters.first?.request.rewritePrompt == false,
            config.modelProxy?.classifierAdapters.first?.request.localOnly == true,
            config.modelProxy?.classifierAdapters.first?.request.minMaxTokens == 128,
            config.modelProxy?.classifierAdapters.first?.request.temperature == 0.3,
            config.modelProxy?.classifierAdapters.first?.extract.skipKeys == ["user", "system"],
            config.modelProxy?.classifierAdapters.first?.response.severityTag == "risk",
            config.modelProxy?.classifierAdapters.first?.response.threshold
                == expected.adapterThreshold,
            config.modelProxy?.classifierAdapters.first?.response.passStopReasons == ["stop"],
            config.modelProxy?.classifierAdapters.first?.rewriteInstruction
                == "Classify the action.",
            config.modelProxy?.providers.first?.name == expected.providerName,
            config.modelProxy?.providers.first?.models == ["m1", "m2"],
            config.modelProxy?.providers.first?.aliases == ["alias": "m2"],
            config.modelProxy?.pricing.currencySymbol == expected.currencySymbol,
            config.modelProxy?.pricing.models.first?.provider == expected.providerName,
            config.modelProxy?.pricing.models.first?.model == expected.priceModel,
            config.modelProxy?.pricing.models.first?.formula == expected.priceFormula,
            config.modelProxy?.outputFilter.rules.first?.dropLines == ["^npm warn"],
            config.modelProxy?.clientText?.injectedTags == ["<tag>"],
            config.rss.daily.quality.threshold == expected.qualityThreshold,
            config.rss.daily.filterTypes == ["advertisement"],
            config.rss.daily.quality.onError == "filter"
        else {
            throw ValidationError("persisted values do not match settings edits")
        }
    }
}
