import AppKit
import SwiftUI

struct ClassifierSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var store: ClassifierRuleStore

    init(model: SettingsModel) {
        self.model = model
        _store = ObservedObject(wrappedValue: model.classifierStore)
    }

    var body: some View {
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
