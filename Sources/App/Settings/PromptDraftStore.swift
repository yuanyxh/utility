import Foundation

@MainActor
final class PromptDraftStore: ObservableObject {
    struct ItemState: Identifiable {
        let entry: PromptCatalogEntry
        var draft: String
        var savedDraft: String
        let builtin: String
        var hasOverride: Bool
        var removeOnSave: Bool
        var fileInvalid: Bool
        var issues: [PromptValidationIssue]

        var id: String { entry.key }
        var isModified: Bool { draft != savedDraft || removeOnSave }
        var isCustomized: Bool { hasOverride || draft != builtin }
        var displayIssues: [PromptValidationIssue] {
            fileInvalid ? [.invalidOverrideFile] + issues : issues
        }
    }

    struct ApplyResult: Equatable {
        var saved: [String] = []
        var removed: [String] = []
        var gatewayTouched = false
        var errors: [String] = []
    }

    @Published private(set) var items: [ItemState] = []

    let catalog: PromptCatalog
    let configDir: URL
    private let builtinProvider: (String, String?) -> String?
    private let trash: ((URL) throws -> Void)?

    init(
        catalog: PromptCatalog = .shared,
        configDir: URL = AppPaths.configDir,
        builtinProvider: ((String, String?) -> String?)? = nil,
        trash: ((URL) throws -> Void)? = nil,
    ) {
        self.catalog = catalog
        self.configDir = configDir
        self.builtinProvider = builtinProvider ?? { PromptManager.shared.builtinBody(for: $0, language: $1) }
        self.trash = trash
        reload()
    }

    var groupedItems: [(group: PromptGroup, items: [ItemState])] {
        catalog.groupedEntries.map { bucket in
            let states = bucket.entries.compactMap { entry in
                items.first(where: { $0.entry.key == entry.key })
            }
            return (bucket.group, states)
        }
    }

    func item(for key: String) -> ItemState? {
        items.first { $0.entry.key == key }
    }

    func reload() {
        items = catalog.entries.map { entry in
            let builtin = builtinProvider(entry.key, nil) ?? ""
            let url = PromptManager.shared.overrideFileURL(for: entry.key, in: configDir)
            let exists = FileManager.default.fileExists(atPath: url.path)
            let override =
                exists
                ? PromptManager.shared.overrideBody(for: entry.key, in: configDir)
                : nil
            let fileInvalid = exists && override == nil
            let draft = override ?? builtin
            return ItemState(
                entry: entry,
                draft: draft,
                savedDraft: draft,
                builtin: builtin,
                hasOverride: exists,
                removeOnSave: false,
                fileInvalid: fileInvalid,
                issues: catalog.validate(feature: entry.key, body: draft),
            )
        }
    }

    /// Refresh pristine items for the current UI language; keep unsaved edits.
    func refreshForLanguage() {
        var updated = items
        for index in updated.indices where !updated[index].isModified && !updated[index].hasOverride {
            let builtin = builtinProvider(updated[index].entry.key, nil) ?? ""
            updated[index] = ItemState(
                entry: updated[index].entry,
                draft: builtin,
                savedDraft: builtin,
                builtin: builtin,
                hasOverride: false,
                removeOnSave: false,
                fileInvalid: false,
                issues: catalog.validate(feature: updated[index].entry.key, body: builtin),
            )
        }
        items = updated
    }

    func setDraft(_ text: String, for key: String) {
        guard let index = items.firstIndex(where: { $0.entry.key == key }) else { return }
        items[index].draft = text
        items[index].removeOnSave = false
        if items[index].fileInvalid && text != items[index].builtin {
            items[index].fileInvalid = false
        }
        items[index].issues = catalog.validate(feature: key, body: text)
    }

    func restoreDefault(for key: String) {
        guard let index = items.firstIndex(where: { $0.entry.key == key }) else { return }
        items[index].draft = items[index].builtin
        items[index].issues = catalog.validate(feature: key, body: items[index].builtin)
        items[index].removeOnSave = items[index].hasOverride
    }

    func validateAll() -> [String] {
        var errors: [String] = []
        for index in items.indices {
            let key = items[index].entry.key
            items[index].issues = catalog.validate(feature: key, body: items[index].draft)
            if items[index].removeOnSave { continue }
            if items[index].fileInvalid && items[index].draft == items[index].builtin {
                errors.append("\(key): \(PromptValidationIssue.invalidOverrideFile.message)")
            }
            for issue in items[index].issues {
                errors.append("\(key): \(issue.message)")
            }
        }
        return errors
    }

    func applyChanges() -> ApplyResult {
        let validationErrors = validateAll()
        if !validationErrors.isEmpty {
            var result = ApplyResult()
            result.errors = validationErrors
            return result
        }
        var result = ApplyResult()
        for index in items.indices {
            let item = items[index]
            let key = item.entry.key
            let normalizedDraft = item.draft
            let shouldRemove: Bool
            if item.removeOnSave {
                shouldRemove = true
            } else if item.hasOverride && normalizedDraft == item.builtin && !item.fileInvalid {
                shouldRemove = true
            } else {
                shouldRemove = false
            }
            let shouldSave =
                !shouldRemove
                && normalizedDraft != item.builtin
                && (normalizedDraft != item.savedDraft || item.fileInvalid || !item.hasOverride)
            do {
                if shouldRemove {
                    let removed = try PromptManager.shared.removeOverride(
                        feature: key, in: configDir, trash: trash
                    )
                    if removed {
                        result.removed.append(key)
                        markGatewayTouched(key: key, result: &result)
                    }
                    items[index].hasOverride = false
                    items[index].fileInvalid = false
                } else if shouldSave {
                    try PromptManager.shared.saveOverride(
                        feature: key, body: normalizedDraft, in: configDir, catalog: catalog
                    )
                    result.saved.append(key)
                    items[index].hasOverride = true
                    items[index].fileInvalid = false
                    markGatewayTouched(key: key, result: &result)
                }
                items[index].savedDraft = normalizedDraft
                items[index].removeOnSave = false
            } catch {
                result.errors.append("\(key): \(error.localizedDescription)")
            }
        }
        return result
    }

    private func markGatewayTouched(key: String, result: inout ApplyResult) {
        guard let entry = catalog.entry(for: key) else { return }
        let group = PromptGroup(id: entry.group, order: 0, runtime: .gateway)
        if PromptCatalog.runtime(for: group) == .gateway {
            result.gatewayTouched = true
        }
    }
}
