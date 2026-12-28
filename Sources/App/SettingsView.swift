import AppKit
import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable {
    case app
    case general
    case clipboard
    case translation
    case stage
    case terminal
    case graph
    case search
    case proxy
    case classifier
    case mcp
    case rss
    case tasks
    case prompts
    case data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .app: L10n.Settings.groupApp
        case .general: L10n.Settings.groupGeneral
        case .clipboard: L10n.Settings.groupClipboard
        case .translation: L10n.Settings.groupTranslation
        case .stage: L10n.Settings.groupStage
        case .terminal: L10n.Settings.groupTerminal
        case .graph: L10n.Settings.groupGraph
        case .search: L10n.Settings.groupSearch
        case .proxy: L10n.Settings.groupProxy
        case .classifier: L10n.Settings.groupClassifierRules
        case .mcp: L10n.Settings.groupMcp
        case .rss: L10n.Settings.groupRss
        case .tasks: L10n.Settings.groupTasks
        case .prompts: L10n.Settings.groupPrompts
        case .data: L10n.Settings.groupData
        }
    }

    var icon: String {
        switch self {
        case .app: "gearshape.2"
        case .general: "slider.horizontal.3"
        case .clipboard: "doc.on.clipboard"
        case .translation: "character.bubble"
        case .stage: "tray"
        case .terminal: "terminal"
        case .graph: "square.stack.3d.up"
        case .search: "magnifyingglass"
        case .proxy: "network"
        case .classifier: "checkmark.shield"
        case .mcp: "brain"
        case .rss: "dot.radiowaves.left.and.right"
        case .tasks: "clock"
        case .prompts: "text.quote"
        case .data: "externaldrive"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var category: SettingsCategory
    @State private var showExportSheet = false

    init(model: SettingsModel, initialCategory: SettingsCategory = .app) {
        _model = ObservedObject(wrappedValue: model)
        _category = State(initialValue: initialCategory)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(selection: $category) {
                    ForEach(SettingsCategory.allCases) { item in
                        Label(item.title, systemImage: item.icon)
                            .tag(item)
                    }
                }
                .listStyle(.sidebar)
                .frame(width: 180)

                Divider()

                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            HStack(spacing: 12) {
                statusText
                Spacer()
                Button(L10n.Menu.openConfig) {
                    EventBus.shared.publish(AppEvent.openConfigEditor)
                }
                Button(L10n.Settings.reload) { model.reloadFromDisk() }
                Button(L10n.Settings.save) {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    model.save()
                }
                .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)

            Text(L10n.Settings.backupHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .frame(minWidth: 860, minHeight: 560)
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(model: ExportModel())
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch category {
        case .app:
            AppSettingsView(model: model)
        case .general:
            GeneralSettingsView(model: model)
        case .clipboard:
            ClipboardSettingsView(model: model)
        case .translation:
            TranslationSettingsView(model: model)
        case .stage:
            StageSettingsView(model: model)
        case .terminal:
            TerminalSettingsView(model: model)
        case .graph:
            GraphSettingsView(model: model)
        case .search:
            SearchSettingsView(model: model)
        case .proxy:
            ProxySettingsView(model: model)
        case .classifier:
            ClassifierSettingsView(model: model)
        case .mcp:
            MCPSettingsView(model: model)
        case .rss:
            RSSSettingsView(model: model)
        case .tasks:
            TasksSettingsView(model: model)
        case .prompts:
            PromptsSettingsView(model: model)
        case .data:
            dataDetail
        }
    }

    private var dataDetail: some View {
        Form {
            Section(L10n.Settings.groupData) {
                HStack(spacing: 12) {
                    Text(L10n.Export.sectionHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.Export.openButton) { showExportSheet = true }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var statusText: some View {
        switch model.status {
        case .idle:
            EmptyView()
        case .saved:
            Text(L10n.Settings.saved).foregroundStyle(.green)
        case .failed(let message):
            Text(message).foregroundStyle(.red).lineLimit(3)
        }
    }
}
