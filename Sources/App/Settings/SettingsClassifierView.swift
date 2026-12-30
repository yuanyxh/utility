import AppKit
import SwiftUI

struct ClassifierSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var store: ClassifierRuleStore
    let subpage: SettingsSubpage?
    let onOpen: (SettingsSubpage) -> Void

    init(
        model: SettingsModel,
        subpage: SettingsSubpage?,
        onOpen: @escaping (SettingsSubpage) -> Void,
    ) {
        self.model = model
        _store = ObservedObject(wrappedValue: model.classifierStore)
        self.subpage = subpage
        self.onOpen = onOpen
    }

    @ViewBuilder
    var body: some View {
        switch subpage {
        case .classifierAdapters:
            adaptersPage
        case .classifierRules:
            rulesPage
        default:
            rootPage
        }
    }

    private var rootPage: some View {
        Form {
            Section(L10n.Settings.groupClassifier) {
                SettingsHint(L10n.Settings.hintClassifierIntro)
                SettingsTextField(
                    title: L10n.Settings.fieldProxyClassifierModel,
                    text: model.proxyBinding(\.classifierModel),
                    prompt: L10n.Settings.placeholderModelId,
                    help: L10n.Settings.helpProxyClassifierModel,
                )
                SettingsHint(L10n.Settings.hintRestartRequired)
            }

            Section(L10n.Settings.groupMoreSettings) {
                ForEach(SettingsSubpage.classifierPages, id: \.self) { page in
                    SettingsNavigationRow(title: page.title) {
                        onOpen(page)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var adaptersPage: some View {
        Form {
            Section(L10n.Settings.groupClassifierAdapters) {
                SettingsHint(L10n.Settings.hintClassifierAdapters)
                ClassifierAdaptersEditor(
                    adapters: model.proxyBinding(\.classifierAdapters),
                )
            }
        }
        .formStyle(.grouped)
    }

    private var rulesPage: some View {
        Form {
            Section(L10n.Settings.groupClassifierRules) {
                SettingsHint(L10n.Settings.hintClassifierRulesIntro)
                LabeledContent(L10n.Settings.classifierRulesPath) {
                    HStack(spacing: 8) {
                        Text(store.userDir.path)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L10n.Settings.classifierRulesOpenDir) {
                            if store.ensureDirectoryExists() {
                                NSWorkspace.shared.open(store.userDir)
                            }
                        }
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    validationContent
                    Spacer()
                    Button(L10n.Settings.classifierRulesValidate) {
                        store.refreshValidation()
                    }
                    .disabled(store.validation == .checking)
                }
            }

            ForEach(ClassifierRuleKind.allCases) { kind in
                Section(kind.title) {
                    let kindItems = store.items(for: kind)
                    if kindItems.isEmpty {
                        Text(L10n.Settings.classifierRulesNoFiles)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(kindItems) { item in
                        ClassifierRuleCard(
                            item: item,
                            text: draftBinding(for: item),
                            onDelete: { store.removeItem(id: item.id) },
                            onUndoDelete: { store.undoRemove(id: item.id) },
                            onReveal: {
                                NSWorkspace.shared.activateFileViewerSelecting([
                                    store.url(for: item.relativePath)
                                ])
                            },
                        )
                    }
                    if kind.supportsMultipleFiles || kindItems.isEmpty {
                        Button {
                            store.addFile(kind: kind)
                        } label: {
                            Label(L10n.Settings.classifierRulesAdd, systemImage: "plus")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if store.validation == .idle {
                store.refreshValidation()
            }
        }
    }

    private func draftBinding(for item: ClassifierRuleStore.ItemState) -> Binding<String> {
        Binding(
            get: { store.item(for: item.id)?.draft ?? item.draft },
            set: { store.setDraft($0, for: item.id) },
        )
    }

    @ViewBuilder
    private var validationContent: some View {
        switch store.validation {
        case .idle:
            Text(L10n.Settings.classifierRulesValidateIdle)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.Settings.classifierRulesValidateChecking)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .result(let result):
            switch result.status {
            case .valid:
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        L10n.Settings.classifierRulesValidateOk,
                        systemImage: "checkmark.circle.fill",
                    )
                    .font(.callout)
                    .foregroundStyle(.green)
                    if !result.summary.isEmpty {
                        Text(result.summary)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    if !result.files.isEmpty {
                        Text(
                            L10n.Settings.classifierRulesLoadedFiles(
                                count: result.files.count,
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            case .invalid:
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        L10n.Settings.classifierRulesValidateFailed,
                        systemImage: "xmark.octagon.fill",
                    )
                    .font(.callout)
                    .foregroundStyle(.red)
                    Text(result.message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            case .unavailable:
                Label(
                    L10n.Settings.classifierRulesValidateUnavailable(message: result.message),
                    systemImage: "exclamationmark.triangle.fill",
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .textSelection(.enabled)
            }
        }
    }
}

private struct ClassifierRuleCard: View {
    let item: ClassifierRuleStore.ItemState
    @Binding var text: String
    let onDelete: () -> Void
    let onUndoDelete: () -> Void
    let onReveal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.relativePath)
                    .font(.system(.body, design: .monospaced))
                if item.removeOnSave {
                    Text(L10n.Settings.classifierRulesBadgeRemoved)
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if !item.existsOnDisk {
                    Text(L10n.Settings.classifierRulesBadgeNew)
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                if item.removeOnSave {
                    Button(L10n.Settings.classifierRulesUndoDelete) { onUndoDelete() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                } else {
                    if item.existsOnDisk {
                        Button {
                            onReveal()
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.Settings.classifierRulesReveal)
                        .accessibilityLabel(L10n.Settings.classifierRulesReveal)
                    }
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.Settings.classifierRulesDelete)
                    .accessibilityLabel(L10n.Settings.classifierRulesDelete)
                }
            }
            if item.removeOnSave {
                Text(L10n.Settings.classifierRulesWillDelete)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if item.unreadable {
                Text(L10n.Settings.classifierRulesFileUnreadable(file: item.relativePath))
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                SettingsTextEditorBox(text: $text, minHeight: 140, maxHeight: 300)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}

private struct ClassifierAdaptersEditor: View {
    @Binding var adapters: [ClassifierAdapterConfig]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if adapters.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(adapters.indices, id: \.self) { index in
                if adapters[index].builtin {
                    ClassifierAdapterCard(
                        index: index,
                        adapter: $adapters[index],
                        onDelete: nil,
                    )
                } else {
                    ClassifierAdapterCard(
                        index: index,
                        adapter: $adapters[index],
                        onDelete: { adapters.remove(at: index) },
                    )
                }
            }
            Button {
                adapters.append(ClassifierAdapterConfig())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct ClassifierAdapterCard: View {
    let index: Int
    @Binding var adapter: ClassifierAdapterConfig
    let onDelete: (() -> Void)?

    private var title: String {
        let name = adapter.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        let id = adapter.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if !id.isEmpty { return id }
        return "\(L10n.Settings.fieldAdapterName) \(index + 1)"
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            if adapter.builtin {
                Text(L10n.Settings.badgeBuiltin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            SettingsTextField(
                title: L10n.Settings.fieldAdapterName,
                text: $adapter.name,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterId,
                text: $adapter.id,
                help: L10n.Settings.helpAdapterId,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterEnabled,
                isOn: $adapter.enabled,
            )
            SettingsPicker(
                title: L10n.Settings.fieldAdapterApiFormat,
                selection: Binding(
                    get: { adapter.apiFormat.rawValue },
                    set: {
                        let newFormat = ClassifierAPIFormat(rawValue: $0) ?? .anthropic
                        guard newFormat != adapter.apiFormat else { return }
                        adapter.apiFormat = newFormat
                        if newFormat == .openai {
                            if adapter.response.passStopReasons == ["end_turn", "stop_sequence"] {
                                adapter.response.passStopReasons = ["stop"]
                            }
                            if adapter.response.refusalStopReason == "refusal" {
                                adapter.response.refusalStopReason = "content_filter"
                            }
                        } else {
                            if adapter.response.passStopReasons == ["stop"] {
                                adapter.response.passStopReasons = ["end_turn", "stop_sequence"]
                            }
                            if adapter.response.refusalStopReason == "content_filter" {
                                adapter.response.refusalStopReason = "refusal"
                            }
                        }
                    },
                ),
                help: L10n.Settings.helpAdapterApiFormat,
            ) {
                Text("anthropic").tag("anthropic")
                Text("openai").tag("openai")
            }
            SettingsTextArea(
                title: L10n.Settings.fieldAdapterRewriteInstruction,
                text: $adapter.rewriteInstruction,
                help: L10n.Settings.helpAdapterRewriteInstruction,
            )
            SettingsHelpHeader(
                title: L10n.Settings.groupAdapterClients,
                help: L10n.Settings.helpAdapterClients,
            )
            ClientMatchersEditor(clients: $adapter.clients)
            SettingsHelpHeader(
                title: L10n.Settings.groupAdapterRequest,
                help: L10n.Settings.helpAdapterRequest,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterBypassRewrites,
                isOn: $adapter.request.bypassRewrites,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterRewritePrompt,
                isOn: $adapter.request.rewritePrompt,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterLocalOnly,
                isOn: $adapter.request.localOnly,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterDisableThinking,
                isOn: $adapter.request.disableThinking,
            )
            SettingsIntField(
                title: L10n.Settings.fieldAdapterMinMaxTokens,
                value: $adapter.request.minMaxTokens,
            )
            SettingsDoubleField(
                title: L10n.Settings.fieldAdapterTemperature,
                value: $adapter.request.temperature,
            )
            SettingsIntField(
                title: L10n.Settings.fieldAdapterMaxMessages,
                value: $adapter.request.maxMessages,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterAllowStream,
                isOn: $adapter.request.allowStream,
            )
            SettingsToggle(
                title: L10n.Settings.fieldAdapterAllowTools,
                isOn: $adapter.request.allowTools,
            )
            SettingsHelpHeader(
                title: L10n.Settings.groupAdapterExtract,
                help: L10n.Settings.helpAdapterExtract,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterMessageRole,
                text: $adapter.extract.messageRole,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterTextBlockType,
                text: $adapter.extract.textBlockType,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterTranscriptStart,
                text: $adapter.extract.transcriptStartTag,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterTranscriptEnd,
                text: $adapter.extract.transcriptEndTag,
            )
            SettingsStringList(
                title: L10n.Settings.fieldAdapterSkipKeys,
                items: $adapter.extract.skipKeys,
            )
            SettingsHelpHeader(
                title: L10n.Settings.groupAdapterResponse,
                help: L10n.Settings.helpAdapterResponse,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterSeverityTag,
                text: $adapter.response.severityTag,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterCategoryTag,
                text: $adapter.response.categoryTag,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterThinkingTag,
                text: $adapter.response.thinkingTag,
            )
            SettingsIntField(
                title: L10n.Settings.fieldAdapterThreshold,
                value: $adapter.response.threshold,
            )
            SettingsIntField(
                title: L10n.Settings.fieldAdapterMaxSeverity,
                value: $adapter.response.maxSeverity,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterCategoryPattern,
                text: $adapter.response.categoryPattern,
            )
            SettingsStringList(
                title: L10n.Settings.fieldAdapterPassStopReasons,
                items: $adapter.response.passStopReasons,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterRefusalStopReason,
                text: $adapter.response.refusalStopReason,
            )
            SettingsTextField(
                title: L10n.Settings.fieldAdapterDefaultCategory,
                text: $adapter.response.defaultBlockCategory,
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
