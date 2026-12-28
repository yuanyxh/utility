import SwiftUI

struct PromptsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var store: PromptDraftStore
    let subpage: SettingsSubpage?
    let onOpen: (SettingsSubpage) -> Void

    init(
        model: SettingsModel,
        subpage: SettingsSubpage?,
        onOpen: @escaping (SettingsSubpage) -> Void,
    ) {
        self.model = model
        store = model.promptStore
        self.subpage = subpage
        self.onOpen = onOpen
    }

    @ViewBuilder
    var body: some View {
        if case .promptGroup(let id) = subpage {
            groupPage(id)
        } else {
            rootPage
        }
    }

    private var rootPage: some View {
        Form {
            Section(L10n.Settings.groupPrompts) {
                SettingsHint(L10n.Settings.hintPromptsIntro)
                ForEach(store.groupedItems, id: \.group.id) { bucket in
                    SettingsNavigationRow(
                        title: PromptCatalog.localizedGroupTitle(bucket.group),
                    ) {
                        onOpen(.promptGroup(bucket.group.id))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refreshForLanguage() }
    }

    private func groupPage(_ id: String) -> some View {
        let bucket = store.groupedItems.first { $0.group.id == id }
        return Form {
            if let bucket {
                Section(PromptCatalog.localizedGroupTitle(bucket.group)) {
                    ForEach(bucket.items) { item in
                        PromptItemCard(
                            item: item,
                            text: Binding(
                                get: { store.item(for: item.entry.key)?.draft ?? item.draft },
                                set: { store.setDraft($0, for: item.entry.key) },
                            ),
                            onRestore: { store.restoreDefault(for: item.entry.key) },
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refreshForLanguage() }
    }
}

private struct PromptItemCard: View {
    let item: PromptDraftStore.ItemState
    @Binding var text: String
    let onRestore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.entry.key)
                    .font(.system(.body, design: .monospaced))
                Text(PromptCatalog.localizedName(for: item.entry.key))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if item.hasOverride && !item.fileInvalid {
                    Text(L10n.Settings.promptBadgeCustom)
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
                if item.hasOverride || item.draft != item.builtin {
                    Button(L10n.Settings.promptRestoreDefault) { onRestore() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(L10n.Settings.promptRestoreHelp)
                }
            }
            SettingsTextEditorBox(text: $text, minHeight: 150, maxHeight: 320)
            ForEach(
                Array(item.displayIssues.enumerated()),
                id: \.offset,
            ) { _, issue in
                Text(issue.message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}
