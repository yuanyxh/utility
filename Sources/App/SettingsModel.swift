import Foundation
import SwiftUI

/// Editable copy of the config shown by the settings window.
@MainActor
final class SettingsModel: ObservableObject {
    enum Status: Equatable {
        case idle
        case saved
        case failed(String)
    }

    @Published var config: AppConfig
    @Published private(set) var status: Status = .idle
    @Published private(set) var qualityProfileOptions: [String]
    let promptStore: PromptDraftStore
    let classifierStore: ClassifierRuleStore

    private var languageObserver: NSObjectProtocol?

    init(
        config: AppConfig = ConfigManager.shared.config,
        promptStore: PromptDraftStore? = nil,
        classifierStore: ClassifierRuleStore? = nil,
    ) {
        self.config = config
        qualityProfileOptions = SettingsOptions.qualityProfileNames
        self.promptStore = promptStore ?? PromptDraftStore()
        self.classifierStore = classifierStore ?? ClassifierRuleStore()
        languageObserver = NotificationCenter.default.addObserver(
            forName: L10n.languageDidChange, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.promptStore.refreshForLanguage()
                self?.objectWillChange.send()
            }
        }
        EventBus.shared.subscribe(AppEvent.configDidLoad) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.config = ConfigManager.shared.config
                self.qualityProfileOptions = SettingsOptions.qualityProfileNames
                self.status = .idle
            }
        }
    }

    func reload() {
        config =
            (try? ConfigManager.shared.readConfigFromDisk())
            ?? ConfigManager.shared.config
        qualityProfileOptions = SettingsOptions.qualityProfileNames
        status = .idle
    }

    /// Reloads the runtime config from disk, then refreshes the form.
    func reloadFromDisk() {
        do {
            try ConfigManager.shared.reload()
            config = ConfigManager.shared.config
            qualityProfileOptions = SettingsOptions.qualityProfileNames
            promptStore.reload()
            classifierStore.reload()
            classifierStore.refreshValidation()
            status = .idle
            EventBus.shared.publish(AppEvent.configReloaded)
        } catch {
            status = .failed(L10n.Settings.reloadFailed(message: error.localizedDescription))
        }
    }

    func save() {
        var candidate = config
        let duplicateErrors = Self.aliasDuplicateErrors(config)
        Self.clean(&candidate)
        qualityProfileOptions = SettingsOptions.qualityProfileNames
        let errors = duplicateErrors + validate(candidate)
        let promptErrors = promptStore.validateAll()
        let classifierErrors =
            classifierStore.hasPendingChanges ? classifierStore.validateAll() : []
        guard errors.isEmpty, promptErrors.isEmpty, classifierErrors.isEmpty else {
            status = .failed(
                (errors + promptErrors + classifierErrors).joined(separator: "\n"))
            return
        }
        do {
            try ConfigManager.shared.apply(candidate)
            config = ConfigManager.shared.config
            qualityProfileOptions = SettingsOptions.qualityProfileNames
            let promptResult = promptStore.applyChanges()
            if promptResult.gatewayTouched {
                reloadGatewayPrompts()
            }
            guard promptResult.errors.isEmpty else {
                status = .failed(promptResult.errors.joined(separator: "\n"))
                return
            }
            let classifierResult = classifierStore.applyChanges()
            guard classifierResult.errors.isEmpty else {
                status = .failed(classifierResult.errors.joined(separator: "\n"))
                return
            }
            status = .saved
        } catch let error as ConfigApplyError {
            status = .failed(localize(error))
        } catch {
            status = .failed(L10n.Settings.saveFailed(message: error.localizedDescription))
        }
    }

    private func reloadGatewayPrompts() {
        Task {
            do {
                try await MCPClient.shared.reloadPrompts()
            } catch {
                debugLog("[Settings] gateway prompt reload skipped: \(error)")
            }
        }
    }

    /// Binding into the optional `mcp` section; editing materializes defaults only then.
    func mcpBinding<T>(_ keyPath: WritableKeyPath<MCPConfig, T>) -> Binding<T> {
        Binding(
            get: { (self.config.mcp ?? MCPConfig())[keyPath: keyPath] },
            set: { value in
                var mcp = self.config.mcp ?? MCPConfig()
                mcp[keyPath: keyPath] = value
                self.config.mcp = mcp
            },
        )
    }

    /// Binding into the optional `modelProxy` section.
    func proxyBinding<T>(_ keyPath: WritableKeyPath<ModelProxyConfig, T>) -> Binding<T> {
        Binding(
            get: { (self.config.modelProxy ?? ModelProxyConfig())[keyPath: keyPath] },
            set: { value in
                var proxy = self.config.modelProxy ?? ModelProxyConfig()
                proxy[keyPath: keyPath] = value
                self.config.modelProxy = proxy
            },
        )
    }

    /// Binding into the optional `modelProxy.clientText` section.
    func proxyClientTextBinding<T>(
        _ keyPath: WritableKeyPath<ClientTextConfig, T>,
    ) -> Binding<T> {
        Binding(
            get: { (self.config.modelProxy?.clientText ?? ClientTextConfig())[keyPath: keyPath] },
            set: { value in
                var proxy = self.config.modelProxy ?? ModelProxyConfig()
                var text = proxy.clientText ?? ClientTextConfig()
                text[keyPath: keyPath] = value
                proxy.clientText = text
                self.config.modelProxy = proxy
            },
        )
    }

    func validate() -> [String] {
        validate(config)
    }

    func validate(_ config: AppConfig) -> [String] {
        var errors: [String] = Self.aliasDuplicateErrors(config)

        func range(_ field: String, _ value: Double, _ low: Double, _ high: Double) {
            guard value < low || value > high else { return }
            errors.append(
                L10n.Settings.errorOutOfRange(
                    field: field, min: Self.number(low), max: Self.number(high),
                ))
        }
        func nonNegative(_ field: String, _ value: Double) {
            if value < 0 {
                errors.append(L10n.Settings.errorNegative(field: field))
            }
        }
        func nonNegative(_ field: String, _ value: Int) {
            nonNegative(field, Double(value))
        }
        func positive(_ field: String, _ value: Double) {
            if value <= 0 {
                errors.append(L10n.Settings.errorPositive(field: field))
            }
        }
        func port(_ field: String, _ value: Int) {
            if value < 0 || value > 65535 {
                errors.append(
                    L10n.Settings.errorOutOfRange(field: field, min: "0", max: "65535"))
            }
        }
        func required(_ field: String, _ value: String) {
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append(L10n.Settings.errorEmpty(field: field))
            }
        }
        func hotkey(_ field: String, _ value: String) {
            if !HotkeyManager.isValid(value) {
                errors.append(L10n.Settings.errorHotkeyInvalid(field: field))
            }
        }
        func cron(_ field: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if !TaskScheduler.isValidCron(trimmed) {
                errors.append(L10n.Settings.errorCronInvalid(field: field))
            }
        }
        func option(_ field: String, _ value: String, _ options: [String]) {
            if !options.contains(value) {
                errors.append(L10n.Settings.errorUnknownOption(field: field, value: value))
            }
        }
        func language(_ field: String, _ value: String, allowAuto: Bool) {
            let codes = TranslationLanguages.all
                .filter { allowAuto || $0.code != "auto" }
                .map(\.code)
            option(field, value, codes)
        }

        range(L10n.Settings.fieldClipboardPollInterval, config.clipboard.pollInterval, 0.05, 5)
        range(L10n.Settings.fieldFontSize, config.terminal.fontSize, 8, 32)
        nonNegative(L10n.Settings.fieldClipboardMaxDays, Double(config.clipboard.maxDays))
        nonNegative(L10n.Settings.fieldMaxAgeDays, Double(config.rss.daily.maxAgeDays))

        hotkey(L10n.Settings.fieldClipboardHotkey, config.clipboard.hotkey)
        hotkey(L10n.Settings.fieldTranslationHotkey, config.translation.hotkey)
        hotkey(L10n.Settings.fieldTranslationHotkeyOcr, config.translation.hotkeyOCR)
        hotkey(L10n.Settings.fieldTerminalHotkey, config.terminal.hotkey)
        language(L10n.Settings.fieldSourceLang, config.translation.sourceLang, allowAuto: true)
        language(L10n.Settings.fieldTargetLang, config.translation.targetLang, allowAuto: true)
        language(L10n.Settings.fieldFirstLang, config.translation.firstLang, allowAuto: false)
        language(L10n.Settings.fieldSecondLang, config.translation.secondLang, allowAuto: false)

        nonNegative(L10n.Settings.fieldLogMaxSize, config.general.logMaxSize)
        nonNegative(L10n.Settings.fieldLogBackupCount, config.general.logBackupCount)
        cron(L10n.Settings.fieldRssDailyCron, config.rss.daily.cron)
        nonNegative(L10n.Settings.fieldTerminalMaxSessions, config.terminal.maxSessions)

        positive(L10n.Settings.fieldSearchTimeout, config.search.runtime.timeoutSeconds)
        range(
            L10n.Settings.fieldSearchConcurrency,
            Double(config.search.runtime.concurrency), 1, 8,
        )
        nonNegative(L10n.Settings.fieldReadMinChars, config.read.minChars)
        for pattern in config.search.engines.adFilters {
            if pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (try? NSRegularExpression(pattern: pattern)) == nil
            {
                errors.append(
                    L10n.Settings.errorInvalidFormat(field: L10n.Settings.fieldSearchAdFilters)
                )
            }
        }

        nonNegative(L10n.Settings.fieldRssMaxConcurrency, config.rss.daily.maxConcurrency)
        nonNegative(L10n.Settings.fieldRssArticleMaxChars, config.rss.daily.articleMaxChars)
        nonNegative(L10n.Settings.fieldRssPreviewChars, config.rss.daily.previewChars)
        nonNegative(L10n.Settings.fieldRssFilterBatch, config.rss.daily.filterBatch)
        nonNegative(L10n.Settings.fieldRssSummaryBatch, config.rss.daily.summaryBatch)
        nonNegative(L10n.Settings.fieldRssMaxDigestLinks, config.rss.daily.maxDigestLinks)
        nonNegative(L10n.Settings.fieldRssFetchTimeout, config.rss.daily.fetchTimeout)
        nonNegative(L10n.Settings.fieldRssLlmTimeout, config.rss.daily.llmTimeout)
        range(
            L10n.Settings.fieldRssQualityThreshold,
            Double(config.rss.daily.quality.threshold), 0, 100,
        )
        option(
            L10n.Settings.fieldRssQualityProfile,
            config.rss.daily.quality.profile,
            SettingsOptions.qualityProfileNames,
        )
        option(
            L10n.Settings.fieldRssQualityOnError,
            config.rss.daily.quality.onError,
            SettingsOptions.qualityOnError,
        )
        nonNegative(L10n.Settings.fieldRssQualityMaxChars, config.rss.daily.quality.maxChars)
        nonNegative(L10n.Settings.fieldRssQualityTimeout, config.rss.daily.quality.timeout)
        nonNegative(L10n.Settings.fieldRssQualityBatchSize, config.rss.daily.quality.batchSize)
        nonNegative(L10n.Settings.fieldRssQualityMaxItems, config.rss.daily.quality.maxItems)

        for (index, feed) in config.rss.feeds.enumerated() {
            required(
                L10n.Settings.errorItemField(
                    field: L10n.Settings.fieldFeedName, index: index + 1,
                ), feed.name)
            required(
                L10n.Settings.errorItemField(
                    field: L10n.Settings.fieldFeedURL, index: index + 1,
                ), feed.url)
        }

        var taskNames = Set<String>()
        for (index, task) in config.tasks.enumerated() {
            let item = { (field: String) in
                L10n.Settings.errorItemField(field: field, index: index + 1)
            }
            let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                errors.append(L10n.Settings.errorEmpty(field: item(L10n.Settings.fieldTaskName)))
            } else if !taskNames.insert(name).inserted {
                errors.append(
                    L10n.Settings.errorDuplicate(
                        field: L10n.Settings.fieldTaskName, value: name,
                    ))
            }
            if task.mode == .cron {
                let trigger = task.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
                if trigger.isEmpty {
                    errors.append(
                        L10n.Settings.errorEmpty(field: item(L10n.Settings.fieldTaskTrigger)))
                } else if !TaskScheduler.isValidCron(trigger) {
                    errors.append(
                        L10n.Settings.errorCronInvalid(
                            field: item(L10n.Settings.fieldTaskTrigger)))
                }
            }
            required(
                item(L10n.Settings.fieldTaskExecCommand),
                task.exec.commandText,
            )
        }

        if let mcp = config.mcp {
            port(L10n.Settings.fieldMcpPort, mcp.port)
            option(
                L10n.Settings.fieldBrainPairMode,
                mcp.brain.pairMode,
                SettingsOptions.brainPairModes,
            )
            for (tool, args) in mcp.toolDefaults {
                guard let allowedArgs = SettingsOptions.toolDefaultArgs[tool] else {
                    errors.append(
                        L10n.Settings.errorUnknownOption(
                            field: L10n.Settings.fieldMcpToolDefaults, value: tool,
                        ))
                    continue
                }
                for arg in args.keys where !allowedArgs.contains(arg) {
                    errors.append(
                        L10n.Settings.errorUnknownOption(
                            field: L10n.Settings.fieldMcpToolDefaults,
                            value: "\(tool).\(arg)",
                        ))
                }
            }
            nonNegative(L10n.Settings.fieldMcpEmbedderIdleUnload, mcp.embedderIdleUnloadSeconds)
            range(
                L10n.Settings.fieldMcpProtectImportance,
                Double(mcp.memoryProtectImportance), 0, 10,
            )
            nonNegative(L10n.Settings.fieldMcpMaxContentChars, mcp.memoryMaxContentChars)
            nonNegative(L10n.Settings.fieldMcpBackupRetentionDays, mcp.backupRetentionDays)
            nonNegative(L10n.Settings.fieldMcpMaxSummaries, mcp.memoryMaxSummaries)
            nonNegative(
                L10n.Settings.fieldMcpMaxSummariesPerEpisode,
                mcp.memoryMaxSummariesPerEpisode,
            )
            range(L10n.Settings.fieldMcpRankRecency, mcp.rankSignalRecency, 0, 1)
            range(L10n.Settings.fieldMcpRankAccess, mcp.rankSignalAccess, 0, 1)
            range(L10n.Settings.fieldMcpRankQuality, mcp.rankSignalQuality, 0, 1)
            range(L10n.Settings.fieldNeuronMaxDepth, Double(mcp.neuron.maxDepth), 1, 5)
            range(L10n.Settings.fieldNeuronBeam, Double(mcp.neuron.beam), 1, 20)
            range(L10n.Settings.fieldNeuronActivationFloor, mcp.neuron.activationFloor, 0, 1)
            nonNegative(L10n.Settings.fieldNeuronArchiveDays, mcp.neuron.archiveDays)
            nonNegative(L10n.Settings.fieldNeuronTrashDays, mcp.neuron.trashDays)
            nonNegative(L10n.Settings.fieldNeuronLlmPairs, mcp.neuron.llmPairs)
            range(
                L10n.Settings.fieldNeuronReviewConcurrency,
                Double(mcp.neuron.reviewConcurrency), 1, 32,
            )
            nonNegative(L10n.Settings.fieldNeuronOrphanSweep, mcp.neuron.orphanSweep)
            nonNegative(L10n.Settings.fieldNeuronOrphanLlmPairs, mcp.neuron.orphanLlmPairs)
            range(L10n.Settings.fieldBrainSparseFloor, mcp.brain.sparseFloor, 0, 1)
            range(L10n.Settings.fieldMcpSummaryHour, Double(mcp.summaryHour), 0, 23)
            nonNegative(L10n.Settings.fieldMcpMaxRestarts, mcp.maxRestarts)
            nonNegative(L10n.Settings.fieldMcpRestartDelay, mcp.restartDelayMs)
        }

        if let proxy = config.modelProxy {
            if proxy.enabled {
                required(L10n.Settings.fieldProxyClassifierModel, proxy.classifierModel)
            }
            port(L10n.Settings.fieldModelProxyPort, proxy.port)
            nonNegative(L10n.Settings.fieldProxyMaxRestarts, proxy.maxRestarts)
            nonNegative(L10n.Settings.fieldProxyRestartDelay, proxy.restartDelayMs)
            nonNegative(L10n.Settings.fieldProxyContextWarnTokens, proxy.contextWarnTokens)
            nonNegative(L10n.Settings.fieldOutputFilterMaxBytes, proxy.outputFilter.maxBytes)
            if proxy.pricing.currencySymbol.unicodeScalars.count != 1 {
                errors.append(L10n.Settings.errorCurrencySymbol)
            }
            let providerNames = Set(
                proxy.providers.map { Self.trimmed($0.name) }.filter { !$0.isEmpty })
            var pricedModels = Set<[String]>()
            for (index, rule) in proxy.pricing.models.enumerated() {
                let item = { (field: String) in
                    L10n.Settings.errorItemField(field: field, index: index + 1)
                }
                let providerField = item(L10n.Settings.fieldProxyPriceProvider)
                required(providerField, rule.provider)
                let modelField = item(L10n.Settings.fieldProxyPriceModel)
                required(modelField, rule.model)
                let providerName = Self.trimmed(rule.provider)
                let modelName = Self.trimmed(rule.model)
                if !providerName.isEmpty, !providerNames.contains(providerName) {
                    errors.append(
                        L10n.Settings.errorPriceProvider(
                            field: providerField, value: providerName))
                }
                if !providerName.isEmpty, !modelName.isEmpty,
                    !pricedModels.insert([providerName, modelName]).inserted
                {
                    errors.append(
                        L10n.Settings.errorDuplicate(
                            field: L10n.Settings.fieldProxyPriceModel,
                            value: "\(providerName)/\(modelName)"))
                }
                required(item(L10n.Settings.fieldProxyPriceFormula), rule.formula)
            }
            for (index, rule) in proxy.outputFilter.rules.enumerated() {
                let item = { (field: String) in
                    L10n.Settings.errorItemField(field: field, index: index + 1)
                }
                required(item(L10n.Settings.fieldRuleCommand), rule.command)
                nonNegative(item(L10n.Settings.fieldRuleMaxBytes), rule.maxBytes)
            }
            var seenAliases: Set<String> = []
            for (index, provider) in proxy.providers.enumerated() {
                let item = { (field: String) in
                    L10n.Settings.errorItemField(field: field, index: index + 1)
                }
                required(item(L10n.Settings.fieldProviderName), provider.name)
                required(item(L10n.Settings.fieldProviderURL), provider.url)
                let models = Set(provider.models.map(Self.trimmed).filter { !$0.isEmpty })
                let aliasField = item(L10n.Settings.fieldProviderAliases)
                for (alias, target) in provider.aliases {
                    let aliasName = Self.trimmed(alias)
                    let targetName = Self.trimmed(target)
                    if aliasName.isEmpty || targetName.isEmpty {
                        errors.append(L10n.Settings.errorEmpty(field: aliasField))
                        continue
                    }
                    if !models.contains(targetName) {
                        errors.append(
                            L10n.Settings.errorAliasModel(field: aliasField, value: targetName))
                    }
                    if !seenAliases.insert(aliasName).inserted {
                        errors.append(
                            L10n.Settings.errorDuplicate(field: aliasField, value: aliasName))
                    }
                }
            }
            var adapterIds = Set<String>()
            for (index, adapter) in proxy.classifierAdapters.enumerated() {
                let item = { (field: String) in
                    L10n.Settings.errorItemField(field: field, index: index + 1)
                }
                let idField = item(L10n.Settings.fieldAdapterId)
                let adapterId = Self.trimmed(adapter.id)
                if adapterId.isEmpty {
                    errors.append(L10n.Settings.errorEmpty(field: idField))
                } else {
                    if adapterId.range(
                        of: "^[a-z0-9][a-z0-9._-]{0,63}$", options: .regularExpression) == nil
                    {
                        errors.append(L10n.Settings.errorInvalidFormat(field: idField))
                    }
                    if !adapterIds.insert(adapterId).inserted {
                        errors.append(
                            L10n.Settings.errorDuplicate(field: idField, value: adapterId))
                    }
                }
                required(item(L10n.Settings.fieldAdapterName), adapter.name)
                nonNegative(item(L10n.Settings.fieldAdapterMinMaxTokens), adapter.request.minMaxTokens)
                range(
                    item(L10n.Settings.fieldAdapterTemperature),
                    adapter.request.temperature, 0, 1)
                positive(
                    item(L10n.Settings.fieldAdapterMaxMessages),
                    Double(adapter.request.maxMessages))
                let validTag: (String) -> Bool = { value in
                    value.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,31}$", options: .regularExpression) != nil
                }
                let extract = adapter.extract
                required(item(L10n.Settings.fieldAdapterMessageRole), extract.messageRole)
                required(item(L10n.Settings.fieldAdapterTextBlockType), extract.textBlockType)
                let startTag = Self.trimmed(extract.transcriptStartTag)
                let endTag = Self.trimmed(extract.transcriptEndTag)
                let startField = item(L10n.Settings.fieldAdapterTranscriptStart)
                let endField = item(L10n.Settings.fieldAdapterTranscriptEnd)
                if startTag.isEmpty {
                    errors.append(L10n.Settings.errorEmpty(field: startField))
                }
                if endTag.isEmpty {
                    errors.append(L10n.Settings.errorEmpty(field: endField))
                }
                if !startTag.isEmpty, startTag == endTag {
                    errors.append(L10n.Settings.errorInvalidFormat(field: endField))
                }
                let response = adapter.response
                let tags: [(String, String)] = [
                    (L10n.Settings.fieldAdapterSeverityTag, response.severityTag),
                    (L10n.Settings.fieldAdapterCategoryTag, response.categoryTag),
                    (L10n.Settings.fieldAdapterThinkingTag, response.thinkingTag),
                ]
                for (label, value) in tags {
                    let field = item(label)
                    let trimmed = Self.trimmed(value)
                    if trimmed.isEmpty {
                        errors.append(L10n.Settings.errorEmpty(field: field))
                    } else if !validTag(trimmed) {
                        errors.append(L10n.Settings.errorInvalidFormat(field: field))
                    }
                }
                positive(
                    item(L10n.Settings.fieldAdapterMaxSeverity),
                    Double(response.maxSeverity))
                if response.maxSeverity > 0 {
                    range(
                        item(L10n.Settings.fieldAdapterThreshold),
                        Double(response.threshold), 0, Double(response.maxSeverity - 1))
                }
                let patternField = item(L10n.Settings.fieldAdapterCategoryPattern)
                let pattern = Self.trimmed(response.categoryPattern)
                if pattern.isEmpty {
                    errors.append(L10n.Settings.errorEmpty(field: patternField))
                } else if (try? NSRegularExpression(pattern: pattern)) == nil {
                    errors.append(L10n.Settings.errorInvalidFormat(field: patternField))
                }
                required(
                    item(L10n.Settings.fieldAdapterPassStopReasons),
                    response.passStopReasons.joined(separator: ","))
                required(
                    item(L10n.Settings.fieldAdapterRefusalStopReason),
                    response.refusalStopReason)
                required(
                    item(L10n.Settings.fieldAdapterDefaultCategory),
                    response.defaultBlockCategory)
                for (clientIndex, client) in adapter.clients.enumerated() {
                    let clientField = L10n.Settings.errorItemField(
                        field: L10n.Settings.groupAdapterClients,
                        index: clientIndex + 1,
                    )
                    let matcherField =
                        "\(item(L10n.Settings.fieldAdapterId)) / \(clientField)"
                    required(matcherField, client.name)
                    if client.userAgentContains.allSatisfy({ Self.isBlank($0) })
                        && client.headerPresent.allSatisfy({ Self.isBlank($0) })
                    {
                        errors.append(
                            L10n.Settings.errorAdapterClientMatcher(field: matcherField))
                    }
                }
            }
        }

        return errors
    }

    /// Drops blank rows added by list editors before validating and saving.
    static func clean(_ config: inout AppConfig) {
        config.ai.model = Self.trimmed(config.ai.model)
        config.clipboard.excludeApps.removeAll(where: Self.isBlank)
        config.graph.languages.removeAll(where: Self.isBlank)
        config.rss.daily.filterTypes.removeAll(where: Self.isBlank)
        for index in config.rss.feeds.indices {
            config.rss.feeds[index].tags.removeAll(where: Self.isBlank)
        }
        if var mcp = config.mcp {
            mcp.noteExcludeDirs.removeAll(where: Self.isBlank)
            mcp.noteExtensions.removeAll(where: Self.isBlank)
            mcp.excludeTags.removeAll(where: Self.isBlank)
            config.mcp = mcp
        }
        if var proxy = config.modelProxy {
            proxy.outputFilter.bypassTools.removeAll(where: Self.isBlank)
            proxy.outputFilter.shellTools.removeAll(where: Self.isBlank)
            for index in proxy.outputFilter.rules.indices {
                proxy.outputFilter.rules[index].dropLines.removeAll(where: Self.isBlank)
                proxy.outputFilter.rules[index].keepLines.removeAll(where: Self.isBlank)
            }
            for index in proxy.providers.indices {
                proxy.providers[index].name = Self.trimmed(proxy.providers[index].name)
                proxy.providers[index].models = proxy.providers[index].models.map(
                    Self.trimmed
                ).filter { !$0.isEmpty }
                var aliases: [String: String] = [:]
                for (alias, target) in proxy.providers[index].aliases {
                    let aliasName = Self.trimmed(alias)
                    let targetName = Self.trimmed(target)
                    guard !aliasName.isEmpty, !targetName.isEmpty else { continue }
                    aliases[aliasName] = targetName
                }
                proxy.providers[index].aliases = aliases
            }
            for index in proxy.classifierAdapters.indices {
                var adapter = proxy.classifierAdapters[index]
                adapter.id = Self.trimmed(adapter.id)
                adapter.name = Self.trimmed(adapter.name)
                adapter.rewriteInstruction = Self.trimmed(adapter.rewriteInstruction)
                adapter.extract.messageRole = Self.trimmed(adapter.extract.messageRole)
                adapter.extract.textBlockType = Self.trimmed(adapter.extract.textBlockType)
                adapter.extract.transcriptStartTag = Self.trimmed(adapter.extract.transcriptStartTag)
                adapter.extract.transcriptEndTag = Self.trimmed(adapter.extract.transcriptEndTag)
                adapter.extract.skipKeys.removeAll(where: Self.isBlank)
                adapter.response.severityTag = Self.trimmed(adapter.response.severityTag)
                adapter.response.categoryTag = Self.trimmed(adapter.response.categoryTag)
                adapter.response.thinkingTag = Self.trimmed(adapter.response.thinkingTag)
                adapter.response.categoryPattern = Self.trimmed(adapter.response.categoryPattern)
                adapter.response.passStopReasons.removeAll(where: Self.isBlank)
                adapter.response.refusalStopReason = Self.trimmed(adapter.response.refusalStopReason)
                adapter.response.defaultBlockCategory = Self.trimmed(adapter.response.defaultBlockCategory)
                for clientIndex in adapter.clients.indices {
                    adapter.clients[clientIndex].name = Self.trimmed(adapter.clients[clientIndex].name)
                    adapter.clients[clientIndex].userAgentContains.removeAll(where: Self.isBlank)
                    adapter.clients[clientIndex].headerPresent.removeAll(where: Self.isBlank)
                }
                proxy.classifierAdapters[index] = adapter
            }
            if var text = proxy.clientText {
                text.continuationPrefixes.removeAll(where: Self.isBlank)
                text.summaryPrefixes.removeAll(where: Self.isBlank)
                text.injectedTags.removeAll(where: Self.isBlank)
                proxy.clientText = text
            }
            proxy.pricing.currencySymbol = Self.trimmed(proxy.pricing.currencySymbol)
            for index in proxy.pricing.models.indices {
                proxy.pricing.models[index].provider = Self.trimmed(
                    proxy.pricing.models[index].provider)
                proxy.pricing.models[index].model = Self.trimmed(
                    proxy.pricing.models[index].model)
                proxy.pricing.models[index].formula = Self.trimmed(
                    proxy.pricing.models[index].formula)
            }
            config.modelProxy = proxy
        }
    }

    private static func aliasDuplicateErrors(_ config: AppConfig) -> [String] {
        guard let proxy = config.modelProxy else { return [] }
        var errors: [String] = []
        for (index, provider) in proxy.providers.enumerated() {
            let field = L10n.Settings.errorItemField(
                field: L10n.Settings.fieldProviderAliases, index: index + 1)
            var seen: Set<String> = []
            for alias in provider.aliases.keys {
                let aliasName = trimmed(alias)
                guard !aliasName.isEmpty else { continue }
                if !seen.insert(aliasName).inserted {
                    errors.append(L10n.Settings.errorDuplicate(field: field, value: aliasName))
                }
            }
        }
        return errors
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isBlank(_ value: String) -> Bool {
        trimmed(value).isEmpty
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }

    private func localize(_ error: ConfigApplyError) -> String {
        switch error {
        case .fileTooLarge:
            L10n.Settings.errorFileTooLarge
        }
    }
}
