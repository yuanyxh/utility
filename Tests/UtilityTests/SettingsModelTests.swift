import XCTest
import Yams

@testable import utility

@MainActor
final class SettingsModelTests: XCTestCase {
    func testBundledTemplatePathsCoveredByCatalog() throws {
        let template = try XCTUnwrap(SettingsCatalog.bundledTemplate())
        let leaves = SettingsCatalog.leafPaths(of: template)
        XCTAssertGreaterThan(leaves.count, 100)
        XCTAssertEqual(SettingsCatalog.missingPaths(leaves), [])

        let unknownCatalog = SettingsCatalog.configPaths.filter { path in
            !leaves.contains { leaf in
                leaf == path || path.hasPrefix(leaf + ".") || leaf.hasPrefix(path + ".")
            }
        }
        XCTAssertEqual(unknownCatalog, [])
    }

    func testSearchConfigDecodesDefaultsAndOverrides() throws {
        let defaults = try YAMLDecoder().decode(
            AppConfig.self, from: Data("{}".utf8),
        )
        XCTAssertEqual(defaults.search.runtime.timeoutSeconds, 25)
        XCTAssertEqual(defaults.search.runtime.parallel, false)
        XCTAssertEqual(defaults.search.runtime.concurrency, 4)

        let yaml = """
            search:
              runtime:
                timeoutSeconds: 12.5
                parallel: true
                concurrency: 2
            """
        let decoded = try YAMLDecoder().decode(
            AppConfig.self, from: Data(yaml.utf8),
        )
        XCTAssertEqual(decoded.search.runtime.timeoutSeconds, 12.5)
        XCTAssertEqual(decoded.search.runtime.parallel, true)
        XCTAssertEqual(decoded.search.runtime.concurrency, 2)
    }

    func testModelProxyClassifierModelDecodesOverride() throws {
        let defaults = try YAMLDecoder().decode(
            AppConfig.self, from: Data("modelProxy: {}".utf8),
        )
        XCTAssertEqual(defaults.modelProxy?.classifierModel, "")
        let yaml = """
            modelProxy:
              classifierModel: custom-model
            """
        let decoded = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        XCTAssertEqual(decoded.modelProxy?.classifierModel, "custom-model")
    }

    func testBindingsMaterializeOptionalSectionsOnEdit() {
        var config = AppConfig()
        config.mcp = nil
        config.modelProxy = nil
        let model = SettingsModel(config: config)

        XCTAssertTrue(model.config.mcp == nil)
        model.mcpBinding(\.enabled).wrappedValue = false
        XCTAssertEqual(model.config.mcp?.enabled, false)

        model.proxyBinding(\.enabled).wrappedValue = true
        XCTAssertEqual(model.config.modelProxy?.enabled, true)
        var adapter = ClassifierAdapterConfig()
        adapter.id = "custom"
        adapter.name = "Custom"
        model.proxyBinding(\.classifierAdapters).wrappedValue = [adapter]
        XCTAssertEqual(model.config.modelProxy?.classifierAdapters.first?.id, "custom")
        model.proxyClientTextBinding(\.injectedTags).wrappedValue = ["tag"]
        XCTAssertEqual(model.config.modelProxy?.clientText?.injectedTags, ["tag"])
    }

    func testValidateRejectsInvalidValues() {
        var config = AppConfig()
        config.clipboard.pollInterval = 9
        config.clipboard.hotkey = "bogus"
        config.terminal.hotkey = "bogus"
        config.search.runtime.timeoutSeconds = 0
        config.search.runtime.concurrency = 9
        config.rss.feeds = [RSSFeedConfig(name: "", url: "", tags: [])]
        config.rss.daily.quality.threshold = 101
        config.tasks = [
            TaskConfig(name: "dup", trigger: "", exec: .sh("echo 1")),
            TaskConfig(name: "dup", trigger: "0 1 * * *", exec: .sh("")),
        ]
        var mcp = MCPConfig()
        mcp.port = 70000
        mcp.neuron.maxDepth = 6
        mcp.rankSignalRecency = 2
        config.mcp = mcp
        var proxy = ModelProxyConfig()
        proxy.port = -1
        var rule = OutputFilterRule()
        rule.maxBytes = -5
        proxy.outputFilter.rules = [rule]
        var provider = ProviderConfig()
        provider.apiFormat = .anthropic
        proxy.providers = [provider]
        config.modelProxy = proxy

        let errors = SettingsModel(config: config).validate()

        XCTAssertTrue(errors.contains(L10n.Settings.errorHotkeyInvalid(field: L10n.Settings.fieldClipboardHotkey)))
        XCTAssertTrue(errors.contains(L10n.Settings.errorHotkeyInvalid(field: L10n.Settings.fieldTerminalHotkey)))
        XCTAssertTrue(errors.contains(L10n.Settings.errorPositive(field: L10n.Settings.fieldSearchTimeout)))
        XCTAssertTrue(
            errors.contains(L10n.Settings.errorOutOfRange(field: L10n.Settings.fieldMcpPort, min: "0", max: "65535")))
        XCTAssertTrue(
            errors.contains(L10n.Settings.errorOutOfRange(field: L10n.Settings.fieldNeuronMaxDepth, min: "1", max: "5"))
        )
        XCTAssertTrue(
            errors.contains(L10n.Settings.errorOutOfRange(field: L10n.Settings.fieldMcpRankRecency, min: "0", max: "1"))
        )
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorOutOfRange(field: L10n.Settings.fieldRssQualityThreshold, min: "0", max: "100")))
        XCTAssertTrue(errors.contains(L10n.Settings.errorDuplicate(field: L10n.Settings.fieldTaskName, value: "dup")))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorEmpty(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldFeedURL, index: 1,
                    )
                )
            )
        )
    }

    func testValidateAcceptsBundledDefaultConfig() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-default-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: directory, resultingItemURL: nil) }
        let config = ConfigManager.readConfigOrDefault(in: directory)

        XCTAssertNotNil(config.mcp)
        XCTAssertTrue(config.mcp?.toolDefaults.isEmpty == true)
        XCTAssertEqual(config.mcp?.excludeTags, ["consolidated"])
        XCTAssertEqual(config.mcp?.embedderIdleUnloadSeconds, 600)
        XCTAssertEqual(config.modelProxy?.outputFilter.maxBytes, 0)
        XCTAssertEqual(config.stage.moveOnDragOut, true)
        XCTAssertEqual(SettingsModel(config: config).validate(), [])
    }

    func testValidateRequiresClassifierModelWhenProxyEnabled() {
        var config = AppConfig()
        var proxy = ModelProxyConfig()
        proxy.enabled = true
        config.modelProxy = proxy
        let errors = SettingsModel(config: config).validate()
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorEmpty(field: L10n.Settings.fieldProxyClassifierModel)))
        proxy.classifierModel = "custom-model"
        config.modelProxy = proxy
        XCTAssertEqual(SettingsModel(config: config).validate(), [])
    }

    func testModelPricingDecodeValidateAndWrite() throws {
        let yaml = """
            modelProxy:
              pricing:
                currencySymbol: "$"
                models:
                  - provider: p-upstream
                    model: upstream-a
                    formula: input_tokens * 1 / 1000
            """
        var config = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        config.modelProxy?.providers = ["p-upstream", "p-other", "a", "a/b", "p"].map {
            name in
            var provider = ProviderConfig()
            provider.name = name
            provider.url = "https://p"
            return provider
        }
        XCTAssertEqual(config.modelProxy?.pricing.currencySymbol, "$")
        XCTAssertEqual(
            config.modelProxy?.pricing.models.first?.provider, "p-upstream")
        XCTAssertEqual(config.modelProxy?.pricing.models.first?.model, "upstream-a")
        XCTAssertEqual(
            config.modelProxy?.pricing.models.first?.formula, "input_tokens * 1 / 1000")
        XCTAssertEqual(SettingsModel(config: config).validate(), [])

        var badSymbol = config
        badSymbol.modelProxy?.pricing.currencySymbol = "US$"
        XCTAssertTrue(
            SettingsModel(config: badSymbol).validate().contains(
                L10n.Settings.errorCurrencySymbol))

        var duplicate = config
        duplicate.modelProxy?.pricing.models.append(ModelPriceRule())
        duplicate.modelProxy?.pricing.models[1].provider = "p-upstream"
        duplicate.modelProxy?.pricing.models[1].model = "upstream-a"
        duplicate.modelProxy?.pricing.models[1].formula = "output_tokens"
        let duplicateErrors = SettingsModel(config: duplicate).validate()
        XCTAssertTrue(
            duplicateErrors.contains(
                L10n.Settings.errorDuplicate(
                    field: L10n.Settings.fieldProxyPriceModel,
                    value: "p-upstream/upstream-a")))

        var otherProvider = config
        otherProvider.modelProxy?.pricing.models.append(ModelPriceRule())
        otherProvider.modelProxy?.pricing.models[1].provider = "p-other"
        otherProvider.modelProxy?.pricing.models[1].model = "upstream-a"
        otherProvider.modelProxy?.pricing.models[1].formula = "output_tokens"
        XCTAssertEqual(SettingsModel(config: otherProvider).validate(), [])

        var slashNames = config
        slashNames.modelProxy?.pricing.models.append(ModelPriceRule())
        slashNames.modelProxy?.pricing.models[0].provider = "a"
        slashNames.modelProxy?.pricing.models[0].model = "b/c"
        slashNames.modelProxy?.pricing.models[1].provider = "a/b"
        slashNames.modelProxy?.pricing.models[1].model = "c"
        slashNames.modelProxy?.pricing.models[1].formula = "output_tokens"
        XCTAssertEqual(SettingsModel(config: slashNames).validate(), [])

        var unknownProvider = config
        unknownProvider.modelProxy?.pricing.models[0].provider = "missing-provider"
        XCTAssertTrue(
            SettingsModel(config: unknownProvider).validate().contains(
                L10n.Settings.errorPriceProvider(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldProxyPriceProvider, index: 1),
                    value: "missing-provider")))

        var missingFormula = config
        missingFormula.modelProxy?.pricing.models = [ModelPriceRule()]
        missingFormula.modelProxy?.pricing.models[0].provider = "p"
        missingFormula.modelProxy?.pricing.models[0].model = "m"
        XCTAssertTrue(
            SettingsModel(config: missingFormula).validate().contains(
                L10n.Settings.errorEmpty(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldProxyPriceFormula, index: 1))))

        var cleaned = config
        var spacedProvider = ProviderConfig()
        spacedProvider.name = " p-upstream "
        spacedProvider.url = "https://p"
        spacedProvider.models = [" upstream-a "]
        cleaned.modelProxy?.providers = [spacedProvider]
        cleaned.modelProxy?.pricing.currencySymbol = " $ "
        cleaned.modelProxy?.pricing.models[0].provider = " p-upstream "
        cleaned.modelProxy?.pricing.models[0].model = " upstream-a "
        cleaned.modelProxy?.pricing.models[0].formula = " input_tokens "
        SettingsModel.clean(&cleaned)
        XCTAssertEqual(cleaned.modelProxy?.pricing.currencySymbol, "$")
        XCTAssertEqual(cleaned.modelProxy?.providers.first?.name, "p-upstream")
        XCTAssertEqual(cleaned.modelProxy?.pricing.models[0].provider, "p-upstream")
        XCTAssertEqual(cleaned.modelProxy?.pricing.models[0].model, "upstream-a")
        XCTAssertEqual(cleaned.modelProxy?.pricing.models[0].formula, "input_tokens")

        let payload = GatewayConfigWriter.serverPayload(config)
        XCTAssertEqual(payload["proxy"]?["strictRouting"], .bool(false))
        XCTAssertEqual(payload["proxy"]?["pricing"]?["currencySymbol"], .string("$"))
        XCTAssertEqual(
            payload["proxy"]?["pricing"]?["models"]?.arrayValue?.first?["provider"],
            .string("p-upstream"))
    }

    func testProxyClassifierConfigGuardRejectsEnabledEmptyModel() {
        var proxy = ModelProxyConfig()
        XCTAssertNil(TokenProxyManager.classifierConfigError(proxy))
        proxy.enabled = true
        XCTAssertNotNil(TokenProxyManager.classifierConfigError(proxy))
        proxy.classifierModel = "custom-model"
        XCTAssertNil(TokenProxyManager.classifierConfigError(proxy))
    }

    func testGatewayConfigWriterDropsRemovedDynamicMapEntries() {
        var config = AppConfig()
        var mcp = MCPConfig()
        mcp.synonyms = ["new": "value"]
        mcp.toolDefaults = ["recall": ["limit": 2]]
        config.mcp = mcp
        let existing: ConfigValue = .object([
            "mcp": .object([
                "unknownSibling": .bool(true),
                "synonyms": .object(["old": .string("gone")]),
                "toolDefaults": .object(["old_tool": .object(["limit": .int(9)])]),
            ])
        ])
        let payload = GatewayConfigWriter.serverPayload(config, existing: existing)
        let serverMCP = payload["mcp"]
        XCTAssertEqual(serverMCP?["unknownSibling"], .bool(true))
        XCTAssertEqual(serverMCP?["synonyms"], .object(["new": .string("value")]))
        XCTAssertNil(serverMCP?["toolDefaults"]?["old_tool"])
    }

    func testValidateAllowsNegativeAiLlmTimeout() {
        var config = AppConfig()
        config.ai.llmTimeout = -1
        XCTAssertEqual(SettingsModel(config: config).validate(), [])
    }

    func testValidateRejectsUnknownConstrainedOptions() {
        var config = AppConfig()
        config.rss.daily.quality.profile = "missing"
        config.rss.daily.quality.onError = "drop"
        config.rss.daily.filterTypes = ["advertisement", "any custom text"]
        config.translation.firstLang = "auto"
        config.translation.sourceLang = "xx"
        var mcp = MCPConfig()
        mcp.brain.pairMode = "v1"
        mcp.toolDefaults = ["missing_tool": ["limit": 1], "recall": ["bad_arg": 1]]
        config.mcp = mcp

        let errors = SettingsModel(config: config).validate()

        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldRssQualityProfile, value: "missing",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldRssQualityOnError, value: "drop",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldFirstLang, value: "auto",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldSourceLang, value: "xx",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldBrainPairMode, value: "v1",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldMcpToolDefaults, value: "missing_tool",
                )))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorUnknownOption(
                    field: L10n.Settings.fieldMcpToolDefaults, value: "recall.bad_arg",
                )))
    }

    func testValidateAcceptsAliasesAndKnownProfiles() throws {
        var config = AppConfig()
        config.rss.daily.filterTypes = ["广告", "shallow", "任意自定义类型"]
        let errors = SettingsModel(config: config).validate()
        XCTAssertEqual(errors, [])

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-profiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: directory, resultingItemURL: nil) }
        let file = GatewayConfigWriter.fileURL(in: directory)
        let yaml = """
            quality:
              profiles:
                custom: {}
                default: {}
            """
        try yaml.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(SettingsOptions.qualityProfileNames(in: file), ["default", "custom"])
    }

    func testValidateRejectsInvalidCron() {
        var config = AppConfig()
        config.rss.daily.cron = "0 25 * * *"
        config.tasks = [
            TaskConfig(
                name: "bad-cron", trigger: "0 1 * *", exec: .sh("echo 1"), enabled: true,
                mode: .cron,
            )
        ]
        let errors = SettingsModel(config: config).validate()
        XCTAssertTrue(errors.contains(L10n.Settings.errorCronInvalid(field: L10n.Settings.fieldRssDailyCron)))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorCronInvalid(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldTaskTrigger, index: 1,
                    )
                )
            )
        )
    }

    func testTolerantDecodeKeepsRestOfOptionalSections() throws {
        let yaml = """
            mcp:
              port: "not-a-number"
              excludeTags: [custom]
              embedderIdleUnloadSeconds: 120
              neuron:
                maxDepth: 4
            modelProxy:
              port: "bad"
              enabled: true
              providers:
                - name: p
                  url: https://p
                  models: "oops"
            """
        let config = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        XCTAssertEqual(config.mcp?.port, 0)
        XCTAssertEqual(config.mcp?.excludeTags, ["custom"])
        XCTAssertEqual(config.mcp?.embedderIdleUnloadSeconds, 120)
        XCTAssertEqual(config.mcp?.neuron.maxDepth, 4)
        XCTAssertEqual(config.mcp?.neuron.beam, 5)
        XCTAssertEqual(config.modelProxy?.port, 0)
        XCTAssertEqual(config.modelProxy?.enabled, true)
        XCTAssertEqual(config.modelProxy?.providers.first?.name, "p")
        XCTAssertEqual(config.modelProxy?.providers.first?.models, [])
    }

    func testMergeUnknownKeysPreservesNestedAndRespectsDynamicMaps() {
        let original: ConfigValue = .object([
            "ai": .object(["baseURL": .string("http://legacy"), "apiKey": .string("sk-legacy")]),
            "search": .object(["runtime": .object(["parallel": .bool(false), "legacyExtra": .string("keep")])]),
            "rss": .object([
                "daily": .object(["quality": .object(["threshold": .int(60), "mode": .string("replace")])])
            ]),
            "mcp": .object(["synonyms": .object(["old": .string("gone")]), "unknownNested": .int(1)]),
        ])
        let updated: ConfigValue = .object([
            "search": .object(["runtime": .object(["parallel": .bool(true)])]),
            "rss": .object(["daily": .object(["quality": .object(["threshold": .int(70)])])]),
            "mcp": .object(["synonyms": .object(["new": .string("here")])]),
        ])
        let merged = ConfigManager.mergeUnknownKeys(updated, original: original, path: "")

        XCTAssertEqual(merged["search"]?["runtime"]?["parallel"], .bool(true))
        XCTAssertEqual(merged["search"]?["runtime"]?["legacyExtra"], .string("keep"))
        XCTAssertEqual(merged["rss"]?["daily"]?["quality"]?["threshold"], .int(70))
        XCTAssertEqual(merged["rss"]?["daily"]?["quality"]?["mode"], .string("replace"))
        XCTAssertEqual(merged["mcp"]?["unknownNested"], .int(1))
        XCTAssertNil(merged["ai"])
        XCTAssertEqual(merged["mcp"]?["synonyms"]?["new"], .string("here"))
        XCTAssertNil(merged["mcp"]?["synonyms"]?["old"])
    }

    func testCleanDropsBlankListRows() {
        var config = AppConfig()
        config.clipboard.excludeApps = ["SecurityAgent", "", "  "]
        config.graph.languages = ["swift", ""]
        config.rss.daily.filterTypes = ["", "advertisement"]
        config.rss.feeds = [RSSFeedConfig(name: "a", url: "https://a", tags: ["x", ""])]
        var mcp = MCPConfig()
        mcp.noteExcludeDirs = ["Private", ""]
        mcp.noteExtensions = ["", "md"]
        mcp.excludeTags = ["consolidated", ""]
        config.mcp = mcp
        var proxy = ModelProxyConfig()
        proxy.outputFilter.bypassTools = ["", "Read"]
        proxy.outputFilter.shellTools = ["Bash", ""]
        var rule = OutputFilterRule()
        rule.command = "npm"
        rule.subcommand = "install"
        rule.dropLines = ["", "^x"]
        rule.keepLines = ["", "^y"]
        proxy.outputFilter.rules = [rule]
        var provider = ProviderConfig()
        provider.name = "p"
        provider.url = "https://p"
        provider.apiFormat = .openai
        provider.models = [" m ", ""]
        provider.aliases = [" alias ": " m ", "": "m", "blank": " "]
        proxy.providers = [provider]
        var adapter = ClassifierAdapterConfig()
        adapter.id = " custom "
        adapter.name = " Custom "
        adapter.clients = [ClientMatcherConfig()]
        proxy.classifierAdapters = [adapter]
        var text = ClientTextConfig()
        text.continuationPrefixes = ["", "go"]
        text.summaryPrefixes = ["s", ""]
        text.injectedTags = ["", "t"]
        proxy.clientText = text
        config.modelProxy = proxy

        SettingsModel.clean(&config)

        XCTAssertEqual(config.clipboard.excludeApps, ["SecurityAgent"])
        XCTAssertEqual(config.graph.languages, ["swift"])
        XCTAssertEqual(config.rss.daily.filterTypes, ["advertisement"])
        XCTAssertEqual(config.rss.feeds[0].tags, ["x"])
        XCTAssertEqual(config.mcp?.noteExcludeDirs, ["Private"])
        XCTAssertEqual(config.mcp?.noteExtensions, ["md"])
        XCTAssertEqual(config.mcp?.excludeTags, ["consolidated"])
        XCTAssertEqual(config.modelProxy?.outputFilter.bypassTools, ["Read"])
        XCTAssertEqual(config.modelProxy?.outputFilter.shellTools, ["Bash"])
        XCTAssertEqual(config.modelProxy?.outputFilter.rules[0].dropLines, ["^x"])
        XCTAssertEqual(config.modelProxy?.outputFilter.rules[0].keepLines, ["^y"])
        XCTAssertEqual(config.modelProxy?.providers[0].models, ["m"])
        XCTAssertEqual(config.modelProxy?.providers[0].aliases, ["alias": "m"])
        XCTAssertEqual(config.modelProxy?.classifierAdapters.first?.id, "custom")
        XCTAssertEqual(config.modelProxy?.classifierAdapters.first?.name, "Custom")
        XCTAssertEqual(config.modelProxy?.classifierAdapters.first?.response.threshold, 50)
        XCTAssertEqual(config.modelProxy?.classifierAdapters.first?.extract.skipKeys, ["user"])
        XCTAssertEqual(config.modelProxy?.clientText?.continuationPrefixes, ["go"])
        XCTAssertEqual(config.modelProxy?.clientText?.summaryPrefixes, ["s"])
        XCTAssertEqual(config.modelProxy?.clientText?.injectedTags, ["t"])
    }

    func testFullConfigYAMLRoundTrip() throws {
        var config = AppConfig()
        config.app.hideDockIcon = true
        config.notifications.enabled = false
        config.general.proxyEnabled = true
        config.ai.model = "m"
        config.clipboard.excludeApps = ["A"]
        config.stage.moveOnDragOut = true
        config.terminal.maxSessions = 9
        config.workspace.agentCli = "/bin/sh"
        config.graph.languages = ["swift"]
        config.search.runtime.timeoutSeconds = 9.5
        config.search.runtime.parallel = true
        config.search.runtime.concurrency = 2
        config.rss.feeds = [RSSFeedConfig(name: "feed", url: "https://feed", tags: ["t"])]
        config.rss.daily.filterTypes = ["news"]
        config.rss.daily.quality.onError = "filter"
        config.tasks = [TaskConfig(name: "t", trigger: "0 1 * * *", exec: .js("1+1"), enabled: false, mode: .manual)]
        var mcp = MCPConfig()
        mcp.port = 9123
        mcp.synonyms = ["a": "b"]
        mcp.toolDefaults = ["recall": ["limit": 3]]
        mcp.neuron.maxDepth = 4
        mcp.brain.replay = false
        config.mcp = mcp
        var proxy = ModelProxyConfig()
        proxy.enabled = true
        var provider = ProviderConfig()
        provider.name = "p"
        provider.url = "https://p"
        provider.apiFormat = .openai
        provider.apiKey = "k"
        provider.models = ["m"]
        provider.aliases = ["alias": "m"]
        proxy.providers = [provider]
        var client = ClientMatcherConfig()
        client.name = "c"
        client.userAgentContains = ["ua"]
        client.headerPresent = ["h"]
        var adapter = ClassifierAdapterConfig()
        adapter.id = "custom"
        adapter.name = "Custom"
        adapter.enabled = false
        adapter.apiFormat = .openai
        adapter.clients = [client]
        adapter.response.threshold = 60
        proxy.classifierAdapters = [adapter]
        var text = ClientTextConfig()
        text.continuationPrefixes = ["c"]
        text.summaryPrefixes = ["s"]
        text.injectedTags = ["t"]
        proxy.clientText = text
        var rule = OutputFilterRule()
        rule.command = "npm"
        rule.subcommand = "i"
        rule.maxBytes = 5
        rule.dropLines = ["x"]
        rule.keepLines = ["y"]
        proxy.outputFilter.rules = [rule]
        config.modelProxy = proxy

        let yaml = try YAMLEncoder().encode(config)
        let decoded = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        let reencoded = try YAMLEncoder().encode(decoded)
        XCTAssertEqual(yaml, reencoded)
        XCTAssertEqual(decoded.search.runtime.concurrency, 2)
        XCTAssertEqual(decoded.tasks.first?.exec.typeName, "js")
        XCTAssertEqual(decoded.tasks.first?.exec.commandText, "1+1")
        XCTAssertEqual(decoded.modelProxy?.clientText?.injectedTags, ["t"])
        XCTAssertEqual(decoded.modelProxy?.classifierAdapters.first?.id, "custom")
        XCTAssertEqual(decoded.modelProxy?.classifierAdapters.first?.apiFormat, .openai)
        XCTAssertEqual(decoded.modelProxy?.classifierAdapters.first?.clients.first?.name, "c")
        XCTAssertEqual(decoded.modelProxy?.providers.first?.aliases, ["alias": "m"])
    }

    func testClassifierAdapterDecodeValidateAndWrite() throws {
        let yaml = """
            modelProxy:
              classifierModel: cls
              classifierAdapters:
                - id: custom
                  name: Custom Adapter
                  builtin: false
                  enabled: true
                  apiFormat: openai
                  clients:
                    - name: client
                      userAgentContains: [agent]
                      headerPresent: [x-test]
                  request:
                    bypassRewrites: false
                    rewritePrompt: false
                    localOnly: true
                    disableThinking: false
                    minMaxTokens: 128
                    temperature: 0.3
                    maxMessages: 3
                    allowStream: true
                    allowTools: true
                  extract:
                    messageRole: developer
                    textBlockType: input_text
                    transcriptStartTag: '<tx>'
                    transcriptEndTag: '</tx>'
                    skipKeys: [user, system]
                  response:
                    severityTag: risk
                    categoryTag: kind
                    thinkingTag: reason
                    threshold: 60
                    maxSeverity: 200
                    categoryPattern: '[A-Za-z ]+'
                    passStopReasons: [stop]
                    refusalStopReason: content_filter
                    defaultBlockCategory: Other
                  rewriteInstruction: Classify only.
            """
        let config = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        let adapter = try XCTUnwrap(config.modelProxy?.classifierAdapters.first)
        XCTAssertEqual(adapter.id, "custom")
        XCTAssertEqual(adapter.apiFormat, .openai)
        XCTAssertEqual(adapter.clients.first?.userAgentContains, ["agent"])
        XCTAssertEqual(adapter.request.rewritePrompt, false)
        XCTAssertEqual(adapter.request.localOnly, true)
        XCTAssertEqual(adapter.request.minMaxTokens, 128)
        XCTAssertEqual(adapter.request.temperature, 0.3)
        XCTAssertEqual(adapter.request.maxMessages, 3)
        XCTAssertEqual(adapter.extract.skipKeys, ["user", "system"])
        XCTAssertEqual(adapter.response.threshold, 60)
        XCTAssertEqual(adapter.response.passStopReasons, ["stop"])
        XCTAssertEqual(adapter.rewriteInstruction, "Classify only.")
        XCTAssertEqual(SettingsModel(config: config).validate(), [])

        var defaults = ClassifierAdapterConfig()
        defaults.id = "defaults"
        defaults.name = "Defaults"
        XCTAssertEqual(defaults.extract.skipKeys, ["user"])
        XCTAssertEqual(defaults.response.passStopReasons, ["end_turn", "stop_sequence"])

        let payload = GatewayConfigWriter.serverPayload(config)
        XCTAssertEqual(
            payload["proxy"]?["classifierAdapters"]?.arrayValue?.first?["apiFormat"],
            .string("openai"))
        XCTAssertEqual(
            payload["proxy"]?["classifierAdapters"]?.arrayValue?.first?["request"]?[
                "rewritePrompt"], .bool(false))
        XCTAssertEqual(
            payload["proxy"]?["classifierAdapters"]?.arrayValue?.first?["request"]?[
                "localOnly"], .bool(true))
        XCTAssertEqual(
            payload["proxy"]?["classifierAdapters"]?.arrayValue?.first?["request"]?[
                "temperature"], .double(0.3))
        XCTAssertEqual(
            payload["proxy"]?["classifierAdapters"]?.arrayValue?.first?["request"]?[
                "minMaxTokens"], .int(128))

        var bad = config
        bad.modelProxy?.classifierAdapters = [
            {
                var item = ClassifierAdapterConfig()
                item.id = "Bad ID"
                item.name = ""
                item.response.severityTag = "1bad"
                item.response.maxSeverity = 50
                item.response.threshold = 50
                item.response.categoryPattern = "["
                return item
            }(),
            {
                var item = ClassifierAdapterConfig()
                item.id = "dup"
                item.name = "First"
                return item
            }(),
            {
                var item = ClassifierAdapterConfig()
                item.id = "dup"
                item.extract.transcriptEndTag = item.extract.transcriptStartTag
                return item
            }(),
        ]
        let errors = SettingsModel(config: bad).validate()
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorInvalidFormat(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterId, index: 1))))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorEmpty(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterName, index: 1))))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorInvalidFormat(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterSeverityTag, index: 1))))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorInvalidFormat(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterCategoryPattern, index: 1))))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorDuplicate(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterId, index: 3), value: "dup")))
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorInvalidFormat(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterTranscriptEnd, index: 3))))
    }

    func testLegacyClientAccelMigratesIntoBuiltinAdapter() throws {
        let template = try XCTUnwrap(ConfigManager.bundledTemplateValue())
        let legacy = try ConfigValue.loadYAML(
            """
            modelProxy:
              classifierModel: cls
              clientAccel:
                enabled: false
                clients:
                  - name: old-client
                    userAgentContains: [old-agent]
                    headerPresent: [x-old]
            """)
        let migrated = ConfigManager.migratingLegacyAdapters(legacy, template: template)
        let yaml = try migrated.yamlString(sortedKeys: false)
        let decoded = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        let adapters = try XCTUnwrap(decoded.modelProxy?.classifierAdapters)
        let builtin = try XCTUnwrap(adapters.first(where: { $0.builtin }))
        XCTAssertFalse(builtin.enabled)
        XCTAssertTrue(builtin.clients.contains(where: { $0.name == "old-client" }))
        XCTAssertTrue(builtin.clients.contains(where: { $0.name == "claude-code:user-agent" }))

        var replaceLegacy = try ConfigValue.loadYAML(
            """
            modelProxy:
              clientAccel:
                replaceDefaults: true
                clients:
                  - name: only-client
                    userAgentContains: [only]
            """)
        replaceLegacy = ConfigManager.migratingLegacyAdapters(
            replaceLegacy, template: template)
        let replaceYaml = try replaceLegacy.yamlString(sortedKeys: false)
        let replaceConfig = try YAMLDecoder().decode(
            AppConfig.self, from: Data(replaceYaml.utf8))
        let replaced = try XCTUnwrap(
            replaceConfig.modelProxy?.classifierAdapters.first(where: { $0.builtin }))
        XCTAssertEqual(replaced.clients.map(\.name), ["only-client"])

        let custom = try ConfigValue.loadYAML(
            """
            modelProxy:
              classifierAdapters:
                - id: custom
                  name: Custom
                  apiFormat: openai
            """)
        XCTAssertEqual(
            ConfigManager.migratingLegacyAdapters(custom, template: template), custom)
    }

    func testClassifierAdapterOpenAIHelperDefaultsAndValidation() throws {
        let yaml = """
            modelProxy:
              classifierAdapters:
                - id: openai-defaults
                  name: OpenAI Defaults
                  apiFormat: openai
            """
        let config = try YAMLDecoder().decode(AppConfig.self, from: Data(yaml.utf8))
        let adapter = try XCTUnwrap(config.modelProxy?.classifierAdapters.first)
        XCTAssertEqual(adapter.response.passStopReasons, ["stop"])
        XCTAssertEqual(adapter.response.refusalStopReason, "content_filter")
        XCTAssertEqual(SettingsModel(config: config).validate(), [])

        var bad = config
        bad.modelProxy?.classifierAdapters[0].response.refusalStopReason = ""
        bad.modelProxy?.classifierAdapters[0].clients = [ClientMatcherConfig()]
        bad.modelProxy?.classifierAdapters[0].clients[0].name = "empty-matcher"
        let errors = SettingsModel(config: bad).validate()
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorEmpty(
                    field: L10n.Settings.errorItemField(
                        field: L10n.Settings.fieldAdapterRefusalStopReason, index: 1))))
        let adapterField = L10n.Settings.errorItemField(
            field: L10n.Settings.fieldAdapterId, index: 1)
        let clientsField = L10n.Settings.errorItemField(
            field: L10n.Settings.groupAdapterClients, index: 1)
        XCTAssertTrue(
            errors.contains(
                L10n.Settings.errorAdapterClientMatcher(
                    field: "\(adapterField) / \(clientsField)")))
    }

    func testProviderAliasValidation() {
        var config = AppConfig()
        var proxy = ModelProxyConfig()
        var first = ProviderConfig()
        first.name = "p"
        first.url = "https://p"
        first.models = ["m"]
        first.aliases = ["missing": "other", "m": "m", "shared": "m"]
        var second = ProviderConfig()
        second.name = "q"
        second.url = "https://q"
        second.models = ["n"]
        second.aliases = ["shared": "n"]
        proxy.providers = [first, second]
        config.modelProxy = proxy
        let errors = SettingsModel(config: config).validate()
        let field = L10n.Settings.errorItemField(
            field: L10n.Settings.fieldProviderAliases, index: 1)
        XCTAssertTrue(
            errors.contains(L10n.Settings.errorAliasModel(field: field, value: "other")))
        let duplicateField = L10n.Settings.errorItemField(
            field: L10n.Settings.fieldProviderAliases, index: 2)
        XCTAssertTrue(
            errors.contains(L10n.Settings.errorDuplicate(field: duplicateField, value: "shared")))

        var shadow = AppConfig()
        var shadowProxy = ModelProxyConfig()
        var shadowProvider = ProviderConfig()
        shadowProvider.name = "p"
        shadowProvider.url = "https://p"
        shadowProvider.models = ["m"]
        shadowProvider.aliases = ["m": "m"]
        shadowProxy.providers = [shadowProvider]
        shadow.modelProxy = shadowProxy
        XCTAssertEqual(SettingsModel(config: shadow).validate(), [])

        var spaced = AppConfig()
        var spacedProxy = ModelProxyConfig()
        var spacedProvider = ProviderConfig()
        spacedProvider.name = "p"
        spacedProvider.url = "https://p"
        spacedProvider.models = ["m"]
        spacedProvider.aliases = ["shared": "m", " shared ": "m"]
        spacedProxy.providers = [spacedProvider]
        spaced.modelProxy = spacedProxy
        let spacedErrors = SettingsModel(config: spaced).validate()
        let spacedField = L10n.Settings.errorItemField(
            field: L10n.Settings.fieldProviderAliases, index: 1)
        XCTAssertTrue(
            spacedErrors.contains(
                L10n.Settings.errorDuplicate(field: spacedField, value: "shared")))
    }

    func testGraphLanguageSelectionRoundTrip() {
        let all = Set(SettingsBuiltinLanguageList.builtIn)
        XCTAssertEqual(SettingsBuiltinLanguageList.encode(all), [])
        XCTAssertEqual(SettingsBuiltinLanguageList.encode(["swift", "python"]), ["swift", "python"])
        XCTAssertEqual(
            SettingsBuiltinLanguageList.encode(all.union(["custom"])),
            SettingsBuiltinLanguageList.builtIn + ["custom"],
        )
    }

    func testExcludedAppNameFromBundle() throws {
        let app = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsApp-\(UUID().uuidString).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: app, resultingItemURL: nil) }
        let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict><key>CFBundleName</key><string>DemoApp</string></dict></plist>
            """
        try plist.write(
            to: contents.appendingPathComponent("Info.plist"),
            atomically: true,
            encoding: .utf8,
        )
        XCTAssertEqual(SettingsAppList.appName(for: app), "DemoApp")
    }

    func testRoundtripRequiresIsolatedHome() {
        XCTAssertFalse(SettingsCheckCommand.isIsolatedHome(current: "/Users/demo", real: "/Users/demo/"))
        XCTAssertTrue(SettingsCheckCommand.isIsolatedHome(current: "/tmp/home", real: "/Users/demo"))
    }

    func testSettingsSubpagesCoverLongPagesWithUniqueSlugs() {
        let subpages = SettingsSubpage.renderable
        XCTAssertEqual(subpages.count, 20)
        XCTAssertEqual(Set(subpages.map(\.slug)).count, subpages.count)
        XCTAssertTrue(subpages.allSatisfy { !$0.title.isEmpty && !$0.slug.isEmpty })
        for page in SettingsSubpage.proxyPages {
            XCTAssertEqual(page.category, .proxy)
        }
        for page in SettingsSubpage.classifierPages {
            XCTAssertEqual(page.category, .classifier)
        }
        for page in SettingsSubpage.mcpPages {
            XCTAssertEqual(page.category, .mcp)
        }
        for page in SettingsSubpage.rssPages {
            XCTAssertEqual(page.category, .rss)
        }
        XCTAssertEqual(
            subpages.filter { $0.category == .prompts }.count,
            PromptCatalog.shared.groupedEntries.count,
        )
    }

    func testTaskExecAccessorsRoundTrip() {
        let cases: [(TaskExecConfig, String)] = [
            (.sh("echo 1"), "sh"),
            (.js("1+1"), "js"),
            (.shortcuts("Daily"), "shortcuts"),
            (.py("print(1)"), "py"),
        ]
        for (exec, type) in cases {
            XCTAssertEqual(exec.typeName, type)
            let rebuilt = TaskExecConfig.make(type: type, command: exec.commandText)
            XCTAssertEqual(rebuilt.typeName, type)
            XCTAssertEqual(rebuilt.commandText, exec.commandText)
        }
    }
}
