import SwiftUI

struct PromptsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var store: PromptDraftStore

    init(model: SettingsModel) {
        self.model = model
        store = model.promptStore
    }

    var body: some View {
        Form {
            Section(L10n.Settings.groupPrompts) {
                SettingsHint(L10n.Settings.hintPromptsIntro)
                ForEach(store.groupedItems, id: \.group.id) { bucket in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(PromptCatalog.localizedGroupTitle(bucket.group))
                            .font(.headline)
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
                    .padding(.vertical, 4)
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
                Text(
                    item.hasOverride && !item.fileInvalid
                        ? L10n.Settings.promptBadgeCustom
                        : L10n.Settings.promptBadgeBuiltin
                )
                .font(.caption)
                .foregroundStyle(
                    item.hasOverride && !item.fileInvalid ? Color.accentColor : .secondary
                )
                if item.hasOverride || item.draft != item.builtin {
                    Button(L10n.Settings.promptRestoreDefault) { onRestore() }
                        .buttonStyle(.borderless)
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
