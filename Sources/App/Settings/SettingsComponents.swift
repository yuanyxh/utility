import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsLayout {
    static let rowVertical: CGFloat = 4
    static let itemSpacing: CGFloat = 10
    static let sectionSpacing: CGFloat = 14
    static let cardPadding: CGFloat = 14
    static let textEditorInset: CGFloat = 8
}

extension View {
    func settingsRow() -> some View {
        padding(.vertical, SettingsLayout.rowVertical)
    }
}

struct SettingsHelpTip: View {
    let text: String
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(text)
        .accessibilityLabel(text)
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .frame(width: 300, alignment: .leading)
                .padding(12)
        }
    }
}

struct SettingsLabel: View {
    let title: String
    var help: String?

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            if let help, !help.isEmpty {
                SettingsHelpTip(text: help)
            }
        }
    }
}

struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool
    var help: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

struct SettingsPicker<Selection: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: Selection
    var help: String?
    @ViewBuilder let content: Content

    var body: some View {
        Picker(selection: $selection) {
            content
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

/// Text field with a clear action for empty-means-default values.
struct SettingsTextField: View {
    let title: String
    @Binding var text: String
    var prompt: String = ""
    var help: String?

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                TextField("", text: $text, prompt: prompt.isEmpty ? nil : Text(prompt))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.clear)
                    .accessibilityLabel(L10n.Settings.clear)
                }
            }
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

/// Secret text field with reveal and clear actions.
struct SettingsSecureField: View {
    let title: String
    @Binding var text: String
    var help: String?
    @State private var revealed = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Group {
                    if revealed {
                        TextField("", text: $text)
                    } else {
                        SecureField("", text: $text)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.clear)
                    .accessibilityLabel(L10n.Settings.clear)
                }
            }
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

struct SettingsPathField: View {
    let title: String
    @Binding var text: String
    let chooseDirectory: Bool
    var help: String?

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                TextField("", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.clear)
                    .accessibilityLabel(L10n.Settings.clear)
                }
                Button(L10n.Settings.choose) {
                    if chooseDirectory {
                        PathPicker.chooseDirectory($text)
                    } else {
                        PathPicker.chooseFile($text)
                    }
                }
            }
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

/// Native file/directory pickers shared by path fields.
enum PathPicker {
    static func chooseDirectory(_ binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = initialDirectory(binding.wrappedValue)
        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
    }

    static func chooseFile(_ binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let parent = (binding.wrappedValue as NSString).deletingLastPathComponent
        panel.directoryURL = initialDirectory(parent) ?? URL(fileURLWithPath: "/bin")
        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
    }

    private static func initialDirectory(_ raw: String) -> URL? {
        let expanded = (raw as NSString).expandingTildeInPath
        guard !expanded.isEmpty else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir) else {
            return nil
        }
        let directory =
            isDir.boolValue ? expanded : (expanded as NSString).deletingLastPathComponent
        return URL(fileURLWithPath: directory)
    }
}

struct SettingsIntField: View {
    let title: String
    @Binding var value: Int
    var help: String?

    var body: some View {
        LabeledContent {
            TextField("", value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 140)
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

struct SettingsDoubleField: View {
    let title: String
    @Binding var value: Double
    var help: String?

    var body: some View {
        LabeledContent {
            TextField("", value: $value, format: .number.precision(.fractionLength(0...4)))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 140)
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

struct SettingsTextEditorBox: View {
    @Binding var text: String
    var minHeight: CGFloat = 70
    var maxHeight: CGFloat = 160

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(SettingsLayout.textEditorInset)
            .frame(minHeight: minHeight, maxHeight: maxHeight)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.secondary.opacity(0.3))
            )
    }
}

struct SettingsTextArea: View {
    let title: String
    @Binding var text: String
    var minHeight: CGFloat = 70
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsLabel(title: title, help: help)
                Spacer()
                if !text.isEmpty {
                    Button(L10n.Settings.clear) { text = "" }
                        .buttonStyle(.borderless)
                }
            }
            SettingsTextEditorBox(text: $text, minHeight: minHeight)
        }
        .settingsRow()
    }
}

struct SettingsHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct SettingsStringList: View {
    let title: String
    @Binding var items: [String]
    var prompt: String = ""
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            if !title.isEmpty {
                SettingsHelpHeader(title: title, help: help)
            }
            if items.isEmpty {
                Text(L10n.Settings.emptyList)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(items.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    TextField("", text: itemBinding(index), prompt: prompt.isEmpty ? nil : Text(prompt))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                    Button {
                        if items.indices.contains(index) {
                            items.remove(at: index)
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.remove)
                    .accessibilityLabel(L10n.Settings.remove)
                }
            }
            Button {
                items.append("")
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
        .settingsRow()
    }

    private func itemBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { items.indices.contains(index) ? items[index] : "" },
            set: { newValue in
                guard items.indices.contains(index) else { return }
                items[index] = newValue
            },
        )
    }
}

struct SettingsAppList: View {
    let title: String
    @Binding var items: [String]
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            SettingsHelpHeader(title: title, help: help)
            if items.isEmpty {
                Text(L10n.Settings.emptyList)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(items.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Text(items[index])
                    Spacer()
                    Button {
                        if items.indices.contains(index) {
                            items.remove(at: index)
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.remove)
                    .accessibilityLabel(L10n.Settings.remove)
                }
                .frame(minHeight: 22)
            }
            Button {
                chooseApps()
            } label: {
                Label(L10n.Settings.addApp, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
        .settingsRow()
    }

    static func appName(for url: URL) -> String {
        let bundle = Bundle(url: url)
        let candidates: [String?] = [
            bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String,
            bundle?.localizedInfoDictionary?["CFBundleName"] as? String,
            bundle?.infoDictionary?["CFBundleDisplayName"] as? String,
            bundle?.infoDictionary?["CFBundleName"] as? String,
        ]
        for candidate in candidates {
            let name = candidate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !name.isEmpty { return name }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.title = L10n.Settings.chooseAppTitle
        panel.prompt = L10n.Settings.add
        panel.allowedContentTypes = [.applicationBundle]
        panel.treatsFilePackagesAsDirectories = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let name = Self.appName(for: url)
            guard !name.isEmpty, !items.contains(name) else { continue }
            items.append(name)
        }
    }
}

struct SettingsBuiltinLanguageList: View {
    let title: String
    @Binding var selection: [String]
    var help: String?

    static let builtIn = [
        "swift", "python", "typescript", "javascript", "vue", "java", "kotlin", "objc",
    ]

    private var options: [String] {
        var result = Self.builtIn
        for value in selection where !value.isEmpty && !result.contains(value) {
            result.append(value)
        }
        return result
    }

    private var enabled: Set<String> {
        let values = selection.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return values.isEmpty ? Set(Self.builtIn) : Set(values)
    }

    static func encode(_ enabled: Set<String>) -> [String] {
        let allBuiltIn = Set(builtIn)
        let extras = enabled.filter { !allBuiltIn.contains($0) }.sorted()
        if extras.isEmpty, allBuiltIn.isSubset(of: enabled) { return [] }
        return builtIn.filter { enabled.contains($0) } + extras
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            SettingsHelpHeader(title: title, help: help)
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), alignment: .leading),
                    GridItem(.flexible(), alignment: .leading),
                ],
                alignment: .leading,
                spacing: 8,
            ) {
                ForEach(options, id: \.self) { language in
                    Toggle(isOn: binding(for: language)) {
                        Text(language)
                            .font(.system(.body, design: .monospaced))
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
        .settingsRow()
    }

    private func binding(for language: String) -> Binding<Bool> {
        Binding(
            get: { enabled.contains(language) },
            set: { isOn in
                var next = enabled
                if isOn {
                    next.insert(language)
                } else {
                    next.remove(language)
                }
                guard !next.isEmpty else { return }
                selection = Self.encode(next)
            },
        )
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    var onDelete: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                if let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label(L10n.Settings.remove, systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }
            content
        }
        .padding(SettingsLayout.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.08))
        )
    }
}

struct SettingsMapEditor: View {
    let title: String
    @Binding var map: [String: String]
    var multiline = false
    var help: String?
    @State private var newKey = ""
    @State private var newValue = ""

    private var trimmedKey: String {
        newKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            if !title.isEmpty {
                SettingsHelpHeader(title: title, help: help)
            }
            if map.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(map.keys.sorted(), id: \.self) { key in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(key)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button(role: .destructive) {
                            map.removeValue(forKey: key)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help(L10n.Settings.remove)
                        .accessibilityLabel(L10n.Settings.remove)
                    }
                    if multiline {
                        SettingsTextEditorBox(
                            text: valueBinding(for: key), minHeight: 70, maxHeight: 140,
                        )
                    } else {
                        TextField("", text: valueBinding(for: key))
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
            HStack(spacing: 8) {
                TextField("", text: $newKey, prompt: Text(L10n.Settings.key))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                TextField("", text: $newValue, prompt: Text(L10n.Settings.value))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                Button(L10n.Settings.add) {
                    guard !trimmedKey.isEmpty, map[trimmedKey] == nil else { return }
                    map[trimmedKey] = newValue
                    newKey = ""
                    newValue = ""
                }
                .disabled(trimmedKey.isEmpty)
            }
        }
        .settingsRow()
    }

    private func valueBinding(for key: String) -> Binding<String> {
        Binding(
            get: { map[key] ?? "" },
            set: { map[key] = $0 },
        )
    }
}

struct SettingsToolDefaultsEditor: View {
    let title: String
    @Binding var defaults: [String: [String: Int]]
    var help: String?
    @State private var newTool = ""
    @State private var newArg = ""
    @State private var newValue = 0

    private var activeTool: String {
        SettingsOptions.toolDefaultArgs[newTool] != nil
            ? newTool : (SettingsOptions.toolNames.first ?? "")
    }

    private var toolArgs: [String] {
        SettingsOptions.toolDefaultArgs[activeTool] ?? []
    }

    private var activeArg: String {
        toolArgs.contains(newArg) ? newArg : (toolArgs.first ?? "")
    }

    private var toolSelection: Binding<String> {
        Binding(
            get: { activeTool },
            set: { tool in
                newTool = tool
                newArg = SettingsOptions.toolDefaultArgs[tool]?.first ?? ""
            },
        )
    }

    private var argSelection: Binding<String> {
        Binding(get: { activeArg }, set: { newArg = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            if !title.isEmpty {
                SettingsHelpHeader(title: title, help: help)
            }
            if defaults.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(defaults.keys.sorted(), id: \.self) { tool in
                VStack(alignment: .leading, spacing: 8) {
                    Text(toolLabel(tool))
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.semibold)
                    ForEach((defaults[tool] ?? [:]).keys.sorted(), id: \.self) { arg in
                        HStack(spacing: 8) {
                            Text(arg)
                                .font(.system(.caption, design: .monospaced))
                            Spacer()
                            TextField("", value: argBinding(tool: tool, arg: arg), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                            Button(role: .destructive) {
                                remove(tool: tool, arg: arg)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help(L10n.Settings.remove)
                            .accessibilityLabel(L10n.Settings.remove)
                        }
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
            HStack(spacing: 8) {
                Picker("", selection: toolSelection) {
                    ForEach(SettingsOptions.toolNames, id: \.self) { tool in
                        Text(toolLabel(tool)).tag(tool)
                    }
                }
                .labelsHidden()
                Picker("", selection: argSelection) {
                    ForEach(toolArgs, id: \.self) { arg in
                        Text(arg).tag(arg)
                    }
                }
                .labelsHidden()
                TextField("", value: $newValue, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 100)
                Button(L10n.Settings.add) {
                    guard !activeTool.isEmpty, !activeArg.isEmpty else { return }
                    defaults[activeTool, default: [:]][activeArg] = newValue
                    newValue = 0
                }
                .disabled(activeTool.isEmpty || activeArg.isEmpty)
            }
        }
        .settingsRow()
    }

    private func toolLabel(_ tool: String) -> String {
        switch tool {
        case "recall": L10n.Settings.toolRecall
        case "catch_up": L10n.Settings.toolCatchUp
        case "project_lookup": L10n.Settings.toolProjectLookup
        case "project_impact": L10n.Settings.toolProjectImpact
        case "websearch_engine": L10n.Settings.toolWebsearchEngine
        case "read_url": L10n.Settings.toolReadURL
        default: L10n.Settings.optionInvalid(value: tool)
        }
    }

    private func argBinding(tool: String, arg: String) -> Binding<Int> {
        Binding(
            get: { defaults[tool]?[arg] ?? 0 },
            set: { value in
                var nested = defaults[tool] ?? [:]
                nested[arg] = value
                defaults[tool] = nested
            },
        )
    }

    private func remove(tool: String, arg: String) {
        var nested = defaults[tool] ?? [:]
        nested.removeValue(forKey: arg)
        if nested.isEmpty {
            defaults.removeValue(forKey: tool)
        } else {
            defaults[tool] = nested
        }
    }
}

struct SettingsFilterTypeList: View {
    let title: String
    @Binding var selection: [String]
    var help: String?

    private var selectedTypes: Set<RSSFilterType> {
        RSSFilterType.resolveSet(selection)
    }

    private var unknownValues: [String] {
        var seen = Set<String>()
        return selection.filter { value in
            RSSFilterType.resolve(value) == nil && seen.insert(value).inserted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            SettingsHelpHeader(title: title, help: help)
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), alignment: .leading),
                    GridItem(.flexible(), alignment: .leading),
                ],
                alignment: .leading,
                spacing: 8,
            ) {
                ForEach(RSSFilterType.allCases, id: \.self) { type in
                    Toggle(isOn: binding(for: type)) {
                        Text(type.label)
                    }
                    .toggleStyle(.checkbox)
                }
            }
            ForEach(unknownValues, id: \.self) { value in
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.Settings.optionInvalid(value: value))
                        .font(.caption)
                    Spacer()
                    Button(role: .destructive) {
                        selection.removeAll { $0 == value }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.remove)
                    .accessibilityLabel(L10n.Settings.remove)
                }
            }
        }
        .settingsRow()
    }

    private func binding(for type: RSSFilterType) -> Binding<Bool> {
        Binding(
            get: { selectedTypes.contains(type) },
            set: { isOn in
                var next = selectedTypes
                if isOn {
                    next.insert(type)
                } else {
                    next.remove(type)
                }
                let canonical = RSSFilterType.allCases
                    .filter { next.contains($0) }
                    .map(\.rawValue)
                selection = canonical + unknownValues
            },
        )
    }
}

struct SettingsPromptTemplatesEditor: View {
    let title: String
    @Binding var templates: [String: String]
    var help: String?
    @State private var newFeature = ""

    private var availableFeatures: [String] {
        SettingsOptions.promptFeatures.filter { templates[$0] == nil }
    }

    private var featureSelection: Binding<String> {
        Binding(
            get: {
                availableFeatures.contains(newFeature)
                    ? newFeature : (availableFeatures.first ?? "")
            },
            set: { newFeature = $0 },
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.itemSpacing) {
            if !title.isEmpty {
                SettingsHelpHeader(title: title, help: help)
            }
            if templates.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(templates.keys.sorted(), id: \.self) { feature in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(featureLabel(feature))
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button(role: .destructive) {
                            templates.removeValue(forKey: feature)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help(L10n.Settings.remove)
                        .accessibilityLabel(L10n.Settings.remove)
                    }
                    SettingsTextEditorBox(
                        text: templateBinding(for: feature), minHeight: 70, maxHeight: 140,
                    )
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
            if !availableFeatures.isEmpty {
                HStack(spacing: 8) {
                    Picker("", selection: featureSelection) {
                        ForEach(availableFeatures, id: \.self) { feature in
                            Text(featureLabel(feature)).tag(feature)
                        }
                    }
                    .labelsHidden()
                    Button(L10n.Settings.add) {
                        let feature = featureSelection.wrappedValue
                        guard !feature.isEmpty else { return }
                        templates[feature] = ""
                    }
                }
            }
        }
        .settingsRow()
    }

    private func featureLabel(_ feature: String) -> String {
        switch feature {
        case "translate": L10n.Settings.promptFeatureTranslate
        case "translate_auto": L10n.Settings.promptFeatureTranslateAuto
        default: L10n.Settings.optionInvalid(value: feature)
        }
    }

    private func templateBinding(for feature: String) -> Binding<String> {
        Binding(
            get: { templates[feature] ?? "" },
            set: { templates[feature] = $0 },
        )
    }
}

/// Picker that keeps a hand-edited value selectable even when outside the offered list.
struct SettingsLanguagePicker: View {
    let title: String
    @Binding var selection: String
    var allowAuto = true
    var help: String?

    private var options: [TranslationLanguages.Option] {
        TranslationLanguages.all.filter { allowAuto || $0.code != "auto" }
    }

    var body: some View {
        Picker(selection: $selection) {
            ForEach(options) { language in
                Text(language.name).tag(language.code)
            }
            if !options.contains(where: { $0.code == selection }) {
                Text(L10n.Settings.optionInvalid(value: selection)).tag(selection)
            }
        } label: {
            SettingsLabel(title: title, help: help)
        }
        .settingsRow()
    }
}

struct SettingsHelpHeader: View {
    let title: String
    var help: String?

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let help, !help.isEmpty {
                SettingsHelpTip(text: help)
            }
        }
    }
}
