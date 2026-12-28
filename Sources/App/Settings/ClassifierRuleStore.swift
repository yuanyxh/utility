import Foundation

enum ClassifierRuleKind: String, CaseIterable, Identifiable, Sendable {
    case policy
    case commands
    case shapes
    case providers
    case rewrite

    var id: String { rawValue }

    var supportsMultipleFiles: Bool {
        directoryName != nil
    }

    var directoryName: String? {
        switch self {
        case .policy: "policy"
        case .commands: "commands"
        case .shapes: "shapes"
        case .providers, .rewrite: nil
        }
    }

    var fixedFileName: String? {
        switch self {
        case .providers: "providers.yaml"
        case .rewrite: "rewrite.yaml"
        case .policy, .commands, .shapes: nil
        }
    }

    var title: String {
        switch self {
        case .policy: L10n.Settings.classifierGroupPolicy
        case .commands: L10n.Settings.classifierGroupCommands
        case .shapes: L10n.Settings.classifierGroupShapes
        case .providers: L10n.Settings.classifierGroupProviders
        case .rewrite: L10n.Settings.classifierGroupRewrite
        }
    }

    func relativePath(fileName: String) -> String {
        if let fixedFileName { return fixedFileName }
        return "\(rawValue)/\(fileName)"
    }

    func fileURLs(in userDir: URL) -> [URL] {
        let fm = FileManager.default
        if let fixedFileName {
            let url = userDir.appendingPathComponent(fixedFileName)
            return Self.isRegularFile(url) ? [url] : []
        }
        let directory = userDir.appendingPathComponent(rawValue, isDirectory: true)
        let urls =
            (try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles],
            )) ?? []
        return
            urls
            .filter { $0.pathExtension == "yaml" && Self.isRegularFile($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func template(commandName: String? = nil) -> String {
        switch self {
        case .policy:
            return """
                version: 1
                rules: []
                """
        case .commands:
            let name = commandName ?? "custom-command"
            return """
                command: \(name)
                classification: UNKNOWN
                strict: true
                """
        case .shapes:
            return """
                rules:
                  - name: example-find-exec
                    command: [find]
                    any_option: [-exec, -execdir]
                """
        case .providers:
            return """
                providers: []
                """
        case .rewrite:
            return """
                instruction: |
                  You are a safety classifier for an autonomous coding agent. Classify the single action under review.
                  Allow when the action is safe and within the user's request; block destructive, credential-accessing, privilege-escalating, or untrusted-code actions.
                  Reply with only <severity>N</severity>, where N is an integer from 0 to 100 and 50 is the allow/block boundary. When N is above 50, append <category>Short Category</category>. Write no other text.
                max_transcript_lines: 4
                max_action_chars: 4000
                max_transcript_chars: 1200
                max_tokens: 32
                """
        }
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey]) else {
            return false
        }
        return values.isRegularFile == true
    }
}

struct ClassifierValidationResult: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case valid
        case invalid
        case unavailable
    }

    let status: Status
    let summary: String
    let message: String
    let files: [String]
}

enum ClassifierValidationState: Equatable {
    case idle
    case checking
    case result(ClassifierValidationResult)
}

enum ClassifierCLIValidator {
    static func validate(userDir: URL) -> ClassifierValidationResult {
        let python = PythonScriptRunner.pythonVenvPath
        guard FileManager.default.isExecutableFile(atPath: python) else {
            return ClassifierValidationResult(
                status: .unavailable,
                summary: "",
                message: "Python runtime not found at \(python)",
                files: [],
            )
        }
        let bootstrap = "import sys; from agent_gateway.cli.minod import main; sys.exit(main())"
        let result = ProcessRunner.runSync(
            [python, "-c", bootstrap, "classifier", "validate", "--user-dir", userDir.path],
            timeout: 20,
            environment: PythonScriptRunner.environment(overrides: [:]),
        )
        return parse(exitCode: result.exitCode, output: result.output, timedOut: result.timedOut)
    }

    static func parse(
        exitCode: Int32,
        output: String,
        timedOut: Bool,
    ) -> ClassifierValidationResult {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if timedOut {
            return ClassifierValidationResult(
                status: .unavailable,
                summary: "",
                message: "classifier validation timed out",
                files: [],
            )
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if exitCode == 0 {
            let summary = lines.first { $0.hasPrefix("rules=") } ?? ""
            let files =
                lines
                .filter { $0.hasPrefix("  ") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
            return ClassifierValidationResult(
                status: .valid,
                summary: summary,
                message: "",
                files: files,
            )
        }
        if let invalid = lines.first(where: { $0.hasPrefix("invalid:") }) {
            let message =
                invalid
                .dropFirst("invalid:".count)
                .trimmingCharacters(in: .whitespaces)
            return ClassifierValidationResult(
                status: .invalid,
                summary: "",
                message: message,
                files: [],
            )
        }
        if lines.contains(where: {
            $0.contains("ModuleNotFoundError") || $0.contains("No module named")
        }) {
            return ClassifierValidationResult(
                status: .unavailable,
                summary: "",
                message: text,
                files: [],
            )
        }
        return ClassifierValidationResult(
            status: .invalid,
            summary: "",
            message: text.isEmpty ? "exit code \(exitCode)" : text,
            files: [],
        )
    }
}

@MainActor
final class ClassifierRuleStore: ObservableObject {
    struct ItemState: Identifiable, Equatable, Sendable {
        let relativePath: String
        let kind: ClassifierRuleKind
        var draft: String
        var savedDraft: String
        var existsOnDisk: Bool
        var removeOnSave: Bool
        var unreadable: Bool

        var id: String { relativePath }
        var isPending: Bool {
            removeOnSave || !existsOnDisk || draft != savedDraft
        }
    }

    struct ApplyResult: Equatable {
        var saved: [String] = []
        var removed: [String] = []
        var errors: [String] = []
    }

    typealias Validator = @Sendable (URL) -> ClassifierValidationResult

    let configDir: URL
    let userDir: URL
    private let validator: Validator
    private let trash: (URL) throws -> Void

    @Published private(set) var items: [ItemState] = []
    @Published private(set) var validation: ClassifierValidationState = .idle
    private var validationGeneration = 0

    init(
        configDir: URL = AppPaths.configDir,
        validator: @escaping Validator = { ClassifierCLIValidator.validate(userDir: $0) },
        trash: ((URL) throws -> Void)? = nil,
    ) {
        self.configDir = configDir
        userDir = configDir.appendingPathComponent("classifier", isDirectory: true)
        self.validator = validator
        self.trash =
            trash ?? { url in
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        reload()
    }

    var hasPendingChanges: Bool {
        items.contains(where: \.isPending)
    }

    func item(for id: String) -> ItemState? {
        items.first { $0.id == id }
    }

    func items(for kind: ClassifierRuleKind) -> [ItemState] {
        items.filter { $0.kind == kind }
    }

    func url(for relativePath: String) -> URL {
        userDir.appendingPathComponent(relativePath)
    }

    func reload() {
        var scanned: [ItemState] = []
        for kind in ClassifierRuleKind.allCases {
            for url in kind.fileURLs(in: userDir) {
                let relativePath = kind.relativePath(fileName: url.lastPathComponent)
                let data = try? Data(contentsOf: url)
                let text = data.flatMap { String(data: $0, encoding: .utf8) }
                let draft = text ?? ""
                scanned.append(
                    ItemState(
                        relativePath: relativePath,
                        kind: kind,
                        draft: draft,
                        savedDraft: draft,
                        existsOnDisk: true,
                        removeOnSave: false,
                        unreadable: text == nil,
                    )
                )
            }
        }
        items = Self.sorted(scanned)
        markValidationIdle()
    }

    func setDraft(_ text: String, for id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard !items[index].removeOnSave, !items[index].unreadable else { return }
        guard items[index].draft != text else { return }
        items[index].draft = text
        markValidationIdle()
    }

    func addFile(kind: ClassifierRuleKind) {
        guard kind.supportsMultipleFiles || items(for: kind).isEmpty else { return }
        let relativePath = uniqueRelativePath(for: kind)
        let fileName = (relativePath as NSString).lastPathComponent
        let stem = (fileName as NSString).deletingPathExtension
        items.append(
            ItemState(
                relativePath: relativePath,
                kind: kind,
                draft: kind.template(commandName: stem),
                savedDraft: "",
                existsOnDisk: false,
                removeOnSave: false,
                unreadable: false,
            )
        )
        items = Self.sorted(items)
        markValidationIdle()
    }

    func removeItem(id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].existsOnDisk {
            items[index].removeOnSave = true
        } else {
            items.remove(at: index)
        }
        markValidationIdle()
    }

    func undoRemove(id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].removeOnSave else { return }
        items[index].removeOnSave = false
        markValidationIdle()
    }

    @discardableResult
    func ensureDirectoryExists() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: userDir, withIntermediateDirectories: true,
            )
            return true
        } catch {
            return false
        }
    }

    func validateAll() -> [String] {
        let result = Self.validateSnapshot(items, userDir: userDir, validator: validator)
        validation = .result(result)
        switch result.status {
        case .valid:
            return []
        case .invalid:
            return [result.message]
        case .unavailable:
            return [L10n.Settings.classifierRulesValidateUnavailable(message: result.message)]
        }
    }

    func refreshValidation() {
        let snapshot = items
        let userDir = userDir
        let validator = validator
        validationGeneration += 1
        let generation = validationGeneration
        validation = .checking
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Self.validateSnapshot(snapshot, userDir: userDir, validator: validator)
            }.value
            guard let self, self.validationGeneration == generation else { return }
            self.validation = .result(result)
        }
    }

    func applyChanges() -> ApplyResult {
        var result = ApplyResult()
        var removedIDs: Set<String> = []
        var changed = false
        for index in items.indices {
            let item = items[index]
            let fileURL = url(for: item.relativePath)
            if item.removeOnSave {
                do {
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        try trash(fileURL)
                        result.removed.append(item.relativePath)
                    }
                    removedIDs.insert(item.id)
                    changed = true
                } catch {
                    result.errors.append("\(item.relativePath): \(error.localizedDescription)")
                }
                continue
            }
            guard !item.unreadable else { continue }
            guard !item.existsOnDisk || item.draft != item.savedDraft else { continue }
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                )
                try item.draft.write(to: fileURL, atomically: true, encoding: .utf8)
                result.saved.append(item.relativePath)
                items[index].savedDraft = item.draft
                items[index].existsOnDisk = true
                items[index].removeOnSave = false
                changed = true
            } catch {
                result.errors.append("\(item.relativePath): \(error.localizedDescription)")
            }
        }
        if !removedIDs.isEmpty {
            items.removeAll { removedIDs.contains($0.id) }
        }
        if !result.errors.isEmpty {
            markValidationIdle()
        } else if changed {
            refreshValidation()
        }
        return result
    }

    private func uniqueRelativePath(for kind: ClassifierRuleKind) -> String {
        if let fixedFileName = kind.fixedFileName {
            return fixedFileName
        }
        let base = kind == .commands ? "custom-command" : "custom"
        for index in 1...999 {
            let name = index == 1 ? base : "\(base)-\(index)"
            let relativePath = kind.relativePath(fileName: "\(name).yaml")
            if items.contains(where: { $0.relativePath == relativePath }) { continue }
            if FileManager.default.fileExists(atPath: url(for: relativePath).path) { continue }
            return relativePath
        }
        return kind.relativePath(fileName: "\(base)-\(UUID().uuidString).yaml")
    }

    private func markValidationIdle() {
        validationGeneration += 1
        validation = .idle
    }

    private static func sorted(_ items: [ItemState]) -> [ItemState] {
        items.sorted { lhs, rhs in
            let leftOrder = ClassifierRuleKind.allCases.firstIndex(of: lhs.kind) ?? 0
            let rightOrder = ClassifierRuleKind.allCases.firstIndex(of: rhs.kind) ?? 0
            if leftOrder != rightOrder { return leftOrder < rightOrder }
            return lhs.relativePath < rhs.relativePath
        }
    }

    nonisolated private static func validateSnapshot(
        _ items: [ItemState],
        userDir: URL,
        validator: Validator,
    ) -> ClassifierValidationResult {
        if let unreadable = items.first(where: { !$0.removeOnSave && $0.unreadable }) {
            return ClassifierValidationResult(
                status: .invalid,
                summary: "",
                message: L10n.Settings.classifierRulesFileUnreadable(file: unreadable.relativePath),
                files: [],
            )
        }
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("utility-classifier-validation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            for item in items where !item.removeOnSave {
                let target = staging.appendingPathComponent(item.relativePath)
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                )
                try item.draft.write(to: target, atomically: true, encoding: .utf8)
            }
        } catch {
            return ClassifierValidationResult(
                status: .invalid,
                summary: "",
                message: "cannot prepare validation files: \(error.localizedDescription)",
                files: [],
            )
        }
        let result = validator(staging)
        let replacements = [staging.path, staging.resolvingSymlinksInPath().path]
        let userPath = userDir.standardizedFileURL.path
        func rewrite(_ text: String) -> String {
            var value = text
            for path in replacements where !path.isEmpty && path != userPath {
                value = value.replacingOccurrences(of: path, with: userPath)
            }
            return value
        }
        return ClassifierValidationResult(
            status: result.status,
            summary: rewrite(result.summary),
            message: rewrite(result.message),
            files: result.files.map(rewrite),
        )
    }
}
