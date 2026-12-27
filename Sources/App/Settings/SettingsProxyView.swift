import SwiftUI

struct ProxySettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupProxy) {
                SettingsHint(L10n.Settings.hintProxyIntro)
                SettingsToggle(
                    title: L10n.Settings.fieldModelProxyEnabled,
                    isOn: model.proxyBinding(\.enabled),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldModelProxyPort,
                    value: model.proxyBinding(\.port),
                    help: L10n.Settings.helpProxyPort,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldProxyMaxRestarts,
                    value: model.proxyBinding(\.maxRestarts),
                    help: L10n.Settings.helpProxyMaxRestarts,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldProxyRestartDelay,
                    value: model.proxyBinding(\.restartDelayMs),
                    help: L10n.Settings.helpProxyRestartDelay,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldProxyToolOutputDedup,
                    isOn: model.proxyBinding(\.toolOutputDedup),
                    help: L10n.Settings.helpProxyToolOutputDedup,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldProxyResponseAnnotation,
                    isOn: model.proxyBinding(\.responseAnnotationEnabled),
                    help: L10n.Settings.helpProxyResponseAnnotation,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldProxyContextWarnTokens,
                    value: model.proxyBinding(\.contextWarnTokens),
                    help: L10n.Settings.helpProxyContextWarnTokens,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldProxyClassifierModel,
                    text: model.proxyBinding(\.classifierModel),
                    prompt: L10n.Settings.placeholderModelId,
                    help: L10n.Settings.helpProxyClassifierModel,
                )
                SettingsHint(L10n.Settings.hintRestartRequired)
            }

            Section(L10n.Settings.groupProxyProviders) {
                SettingsHint(L10n.Settings.hintProxyProviders)
                ProvidersEditor(providers: model.proxyBinding(\.providers))
            }

            Section(L10n.Settings.groupProxyPricing) {
                SettingsHint(L10n.Settings.hintProxyPricing)
                SettingsTextField(
                    title: L10n.Settings.fieldProxyCurrencySymbol,
                    text: model.proxyBinding(\.pricing.currencySymbol),
                    help: L10n.Settings.helpProxyCurrencySymbol,
                )
                ModelPricingRulesEditor(
                    rules: model.proxyBinding(\.pricing.models),
                )
            }

            Section(L10n.Settings.groupProxyOutputFilter) {
                SettingsHint(L10n.Settings.hintOutputFilter)
                SettingsToggle(
                    title: L10n.Settings.fieldOutputFilterEnabled,
                    isOn: model.proxyBinding(\.outputFilter.enabled),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldOutputFilterMaxBytes,
                    value: model.proxyBinding(\.outputFilter.maxBytes),
                    help: L10n.Settings.helpOutputFilterMaxBytes,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldOutputFilterFormatCompress,
                    isOn: model.proxyBinding(\.outputFilter.formatCompress),
                    help: L10n.Settings.helpOutputFilterFormatCompress,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldOutputFilterFoldRepeated,
                    isOn: model.proxyBinding(\.outputFilter.foldRepeatedLines),
                    help: L10n.Settings.helpOutputFilterFoldRepeated,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldOutputFilterBypassTools,
                    items: model.proxyBinding(\.outputFilter.bypassTools),
                    help: L10n.Settings.helpOutputFilterBypassTools,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldOutputFilterShellTools,
                    items: model.proxyBinding(\.outputFilter.shellTools),
                    help: L10n.Settings.helpOutputFilterShellTools,
                )
            }

            Section(L10n.Settings.groupProxyRules) {
                SettingsHint(L10n.Settings.hintOutputFilterRules)
                OutputFilterRulesEditor(
                    rules: model.proxyBinding(\.outputFilter.rules),
                )
            }

            Section(L10n.Settings.groupProxyClientAccel) {
                SettingsHint(L10n.Settings.hintClientAccel)
                SettingsToggle(
                    title: L10n.Settings.fieldClientAccelEnabled,
                    isOn: model.proxyClientAccelBinding(\.enabled),
                    help: L10n.Settings.helpClientAccelEnabled,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldClientAccelReplaceDefaults,
                    isOn: model.proxyClientAccelBinding(\.replaceDefaults),
                    help: L10n.Settings.helpClientAccelReplaceDefaults,
                )
                ClientMatchersEditor(
                    clients: model.proxyClientAccelBinding(\.clients),
                )
            }

            Section(L10n.Settings.groupProxyClientText) {
                SettingsHint(L10n.Settings.hintClientText)
                SettingsToggle(
                    title: L10n.Settings.fieldClientTextReplaceDefaults,
                    isOn: model.proxyClientTextBinding(\.replaceDefaults),
                    help: L10n.Settings.helpClientTextReplaceDefaults,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldClientTextContinuation,
                    items: model.proxyClientTextBinding(\.continuationPrefixes),
                    help: L10n.Settings.helpClientTextContinuation,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldClientTextSummary,
                    items: model.proxyClientTextBinding(\.summaryPrefixes),
                    help: L10n.Settings.helpClientTextSummary,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldClientTextTags,
                    items: model.proxyClientTextBinding(\.injectedTags),
                    help: L10n.Settings.helpClientTextTags,
                )
            }
        }
        .formStyle(.grouped)
    }
}

private struct ProvidersEditor: View {
    @Binding var providers: [ProviderConfig]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if providers.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(providers.indices, id: \.self) { index in
                ProviderCard(
                    index: index,
                    provider: $providers[index],
                    onDelete: { providers.remove(at: index) },
                )
            }
            Button {
                providers.append(ProviderConfig())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct ProviderCard: View {
    let index: Int
    @Binding var provider: ProviderConfig
    let onDelete: () -> Void

    private var title: String {
        let name = provider.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "\(L10n.Settings.fieldProviderName) \(index + 1)" : name
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            SettingsTextField(
                title: L10n.Settings.fieldProviderName,
                text: $provider.name,
                help: L10n.Settings.helpProviderName,
            )
            SettingsTextField(
                title: L10n.Settings.fieldProviderURL,
                text: $provider.url,
                prompt: "https://api.example.com/anthropic",
                help: L10n.Settings.helpProviderURL,
            )
            SettingsPicker(
                title: L10n.Settings.fieldProviderApiFormat,
                selection: Binding(
                    get: { provider.apiFormat.rawValue },
                    set: { provider.apiFormat = ProxyAPIFormat(rawValue: $0) ?? .anthropic },
                ),
                help: L10n.Settings.helpProviderApiFormat,
            ) {
                Text("anthropic").tag("anthropic")
                Text("openai").tag("openai")
            }
            SettingsSecureField(
                title: L10n.Settings.fieldProviderApiKey,
                text: $provider.apiKey,
                help: L10n.Settings.helpProviderApiKey,
            )
            SettingsStringList(
                title: L10n.Settings.fieldProviderModels,
                items: $provider.models,
                help: L10n.Settings.helpProviderModels,
            )
            SettingsMapEditor(
                title: L10n.Settings.fieldProviderAliases,
                map: $provider.aliases,
                help: L10n.Settings.helpProviderAliases,
            )
        }
    }
}

private struct ModelPricingRulesEditor: View {
    @Binding var rules: [ModelPriceRule]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if rules.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(rules.indices, id: \.self) { index in
                ModelPricingRuleCard(
                    index: index,
                    rule: $rules[index],
                    onDelete: { rules.remove(at: index) },
                )
            }
            Button {
                rules.append(ModelPriceRule())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct ModelPricingRuleCard: View {
    let index: Int
    @Binding var rule: ModelPriceRule
    let onDelete: () -> Void

    private var title: String {
        let name = rule.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "\(L10n.Settings.fieldProxyPriceModel) \(index + 1)" : name
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            SettingsTextField(
                title: L10n.Settings.fieldProxyPriceModel,
                text: $rule.model,
                prompt: L10n.Settings.placeholderModelId,
                help: L10n.Settings.helpProxyPriceModel,
            )
            SettingsTextArea(
                title: L10n.Settings.fieldProxyPriceFormula,
                text: $rule.formula,
                help: L10n.Settings.helpProxyPriceFormula,
            )
        }
    }
}

private struct OutputFilterRulesEditor: View {
    @Binding var rules: [OutputFilterRule]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if rules.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(rules.indices, id: \.self) { index in
                OutputFilterRuleCard(
                    index: index,
                    rule: $rules[index],
                    onDelete: { rules.remove(at: index) },
                )
            }
            Button {
                rules.append(OutputFilterRule())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct OutputFilterRuleCard: View {
    let index: Int
    @Binding var rule: OutputFilterRule
    let onDelete: () -> Void

    var body: some View {
        SettingsCard(
            title: "\(L10n.Settings.fieldRuleCommand) \(index + 1)",
            onDelete: onDelete,
        ) {
            SettingsTextField(
                title: L10n.Settings.fieldRuleCommand,
                text: $rule.command,
                help: L10n.Settings.helpRuleCommand,
            )
            SettingsTextField(
                title: L10n.Settings.fieldRuleSubcommand,
                text: $rule.subcommand,
                help: L10n.Settings.helpRuleSubcommand,
            )
            SettingsIntField(
                title: L10n.Settings.fieldRuleMaxBytes,
                value: $rule.maxBytes,
                help: L10n.Settings.helpRuleMaxBytes,
            )
            SettingsStringList(
                title: L10n.Settings.fieldRuleDropLines,
                items: $rule.dropLines,
                help: L10n.Settings.helpRuleDropLines,
            )
            SettingsStringList(
                title: L10n.Settings.fieldRuleKeepLines,
                items: $rule.keepLines,
                help: L10n.Settings.helpRuleKeepLines,
            )
        }
    }
}

private struct ClientMatchersEditor: View {
    @Binding var clients: [ClientMatcherConfig]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if clients.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(clients.indices, id: \.self) { index in
                ClientMatcherCard(
                    index: index,
                    client: $clients[index],
                    onDelete: { clients.remove(at: index) },
                )
            }
            Button {
                clients.append(ClientMatcherConfig())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct ClientMatcherCard: View {
    let index: Int
    @Binding var client: ClientMatcherConfig
    let onDelete: () -> Void

    private var title: String {
        let name = client.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "\(L10n.Settings.fieldClientName) \(index + 1)" : name
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            SettingsTextField(
                title: L10n.Settings.fieldClientName,
                text: $client.name,
                help: L10n.Settings.helpClientName,
            )
            SettingsStringList(
                title: L10n.Settings.fieldClientUserAgents,
                items: $client.userAgentContains,
                help: L10n.Settings.helpClientUserAgents,
            )
            SettingsStringList(
                title: L10n.Settings.fieldClientHeaders,
                items: $client.headerPresent,
                help: L10n.Settings.helpClientHeaders,
            )
        }
    }
}
