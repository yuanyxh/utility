import Foundation
import SwiftUI
import Yams

/// Four-step first-launch state machine: import, check, install, done.
@MainActor
final class SetupModel: ObservableObject {
    enum Step: Int {
        case importConfig = 0
        case check
        case install
        case done
    }

    @Published var step: Step = .importConfig
    @Published var items: [SetupItem] = []
    @Published var checking = false
    @Published var installing = false
    @Published var validating = false
    @Published var logLines: [String] = []
    @Published var error: String?
    @Published private(set) var plan: ArchiveImportPlan?
    @Published private(set) var decisions: [ExternalRestoreDecision] = []
    @Published private(set) var conflicts: [ExternalConflict] = []
    @Published private(set) var currentConfig = AppConfig()
    @Published private(set) var archivedQdrantPath = ""
    @Published private(set) var qdrantDestination: URL?
    @Published private(set) var snapshotRestoreFailed = false

    private let configDir = AppPaths.configDir
    private let onFinish: () -> Void
    private var validationToken = 0

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    var missingRequired: [SetupItem] {
        items.filter { $0.state == .missing && $0.isRequired }
    }

    /// Missing items that the install step can handle, required or not.
    var missingInstallable: [SetupItem] {
        items.filter { $0.state == .missing }
    }

    var allRequiredOK: Bool {
        missingRequired.isEmpty
    }

    /// Archived Qdrant path is missing here; the user picks a new target.
    var needsQdrantDestination: Bool {
        guard !archivedQdrantPath.isEmpty else { return false }
        let expanded = (archivedQdrantPath as NSString).expandingTildeInPath
        return !FileManager.default.fileExists(atPath: expanded)
    }

    var qdrantTarget: String {
        qdrantDestination?.path ?? archivedQdrantPath
    }

    func setQdrantDestination(_ url: URL) {
        qdrantDestination = url
    }

    func itemTitle(_ id: SetupItemID) -> String {
        switch id {
        case .xcodeCLT: L10n.Setup.itemXcode
        case .homebrew: L10n.Setup.itemHomebrew
        case .python: L10n.Setup.itemPython
        case .tmux: L10n.Setup.itemTmux
        case .gateway: L10n.Setup.itemGateway
        case .embedder: L10n.Setup.itemEmbedder
        case .reranker: L10n.Setup.itemReranker
        }
    }

    func roleTitle(_ role: ExternalRole) -> String {
        switch role {
        case .notes: L10n.Setup.roleNotes
        case .rss: L10n.Setup.roleRss
        }
    }

    func originalPath(for role: ExternalRole) -> String? {
        plan?.manifest.external.first { $0.role == role }?.originalPath
    }

    func destination(for role: ExternalRole) -> URL? {
        decisions.first { $0.role == role }?.destination
    }

    func policy(for role: ExternalRole) -> ExternalConflictPolicy {
        decisions.first { $0.role == role }?.policy ?? .skipExisting
    }

    func conflict(for role: ExternalRole) -> ExternalConflict? {
        conflicts.first { $0.role == role }
    }

    func setDestination(_ url: URL, for role: ExternalRole) {
        guard let index = decisions.firstIndex(where: { $0.role == role }) else { return }
        var updated = decisions
        updated[index].destination = url
        decisions = updated
        refreshConflicts()
    }

    /// The picker policy depends on destination contents; rescan off-main-thread.
    /// Directories can be large, so scans are async and token-guarded.
    private func refreshConflicts() {
        guard let plan else { return }
        validationToken += 1
        let token = validationToken
        let decisions = decisions
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scan = ConfigArchive.scanConflicts(plan: plan, decisions: decisions)
            DispatchQueue.main.async {
                guard let self, self.validationToken == token else { return }
                self.conflicts = scan
            }
        }
    }

    func setPolicy(_ policy: ExternalConflictPolicy, for role: ExternalRole) {
        guard let index = decisions.firstIndex(where: { $0.role == role }) else { return }
        decisions[index].policy = policy
    }

    func chooseArchive(_ url: URL) {
        if let plan {
            ConfigArchive.discard(plan)
            self.plan = nil
            decisions = []
            conflicts = []
        }
        validationToken += 1
        let token = validationToken
        validating = true
        error = nil
        let configDir = configDir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let plan = try ConfigArchive.validate(archive: url, configDir: configDir)
                let decisions = ConfigArchive.defaultDecisions(plan: plan)
                let conflicts = ConfigArchive.scanConflicts(plan: plan, decisions: decisions)
                DispatchQueue.main.async {
                    guard let self, self.validationToken == token else {
                        ConfigArchive.discard(plan)
                        return
                    }
                    self.plan = plan
                    self.decisions = decisions
                    self.conflicts = conflicts
                    self.archivedQdrantPath = Self.qdrantPath(in: plan)
                    self.qdrantDestination = nil
                    self.validating = false
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.validationToken == token else { return }
                    self.error = error.localizedDescription
                    self.validating = false
                }
            }
        }
    }

    func abortImport() {
        validationToken += 1
        if let plan {
            ConfigArchive.discard(plan)
        }
        plan = nil
        decisions = []
        conflicts = []
        error = nil
    }

    func skipImport() {
        validationToken += 1
        currentConfig = Self.loadConfig(configDir)
        step = .check
        startCheck()
    }

    func importSelectedArchive() {
        guard let plan else { return }
        validating = true
        error = nil
        let decisions = decisions
        let configDir = configDir
        let qdrantDestination = qdrantDestination
        var remaps: [ExternalRole: URL] = [:]
        for decision in decisions {
            let original = plan.manifest.external.first { $0.role == decision.role }?.originalPath
            if original != decision.destination.path {
                remaps[decision.role] = decision.destination
            }
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var backup: URL?
            do {
                try ConfigArchive.validateExternalDestinations(decisions)
                if !remaps.isEmpty {
                    try ConfigArchive.rewriteConfigPaths(
                        configFile: plan.stagingDir.appendingPathComponent("config/config.yaml"),
                        remaps: remaps,
                    )
                }
                if let qdrantDestination {
                    try ConfigArchive.rewriteQdrantPath(
                        configFile: plan.stagingDir.appendingPathComponent("config/config.yaml"),
                        gatewayConfigFile: plan.stagingDir
                            .appendingPathComponent(GatewayConfigWriter.archivePath),
                        destination: qdrantDestination,
                    )
                }
                let backupURL = try ConfigArchive.applyCore(plan, configDir: configDir)
                backup = backupURL
                if let qdrantDestination {
                    try ConfigArchive.rewriteQdrantPath(
                        configFile: configDir.appendingPathComponent("config.yaml"),
                        gatewayConfigFile: GatewayConfigWriter.fileURL(in: configDir),
                        destination: qdrantDestination,
                    )
                }
                if plan.manifest.gatewayWheel != GatewayInstaller.bundledWheelName {
                    GatewayInstaller.invalidateStamp()
                }
                _ = try ConfigArchive.applyExternal(
                    decisions: decisions,
                    plan: plan,
                    backup: backupURL,
                )
                let snapshotDir = MemorySnapshotService.snapshotDirectory(configDir: configDir)
                if plan.manifest.scope.contains(.memory),
                    FileManager.default.fileExists(atPath: snapshotDir.path)
                {
                    if MemorySnapshotService.gatewayCLIAvailable {
                        let appliedConfig = Self.loadConfig(configDir)
                        _ = try MemorySnapshotService.restore(
                            from: snapshotDir,
                            config: appliedConfig,
                            configDir: configDir,
                            log: { [weak self] line in
                                DispatchQueue.main.async { self?.append(line) }
                            },
                        )
                        MemorySnapshotService.clearPending(configDir: configDir)
                    } else {
                        MemorySnapshotService.markPending(configDir: configDir)
                    }
                }
                ConfigArchive.discard(plan)
                let config = Self.loadConfig(configDir)
                DispatchQueue.main.async {
                    self?.currentConfig = config
                    self?.plan = nil
                    self?.validating = false
                    self?.step = .check
                    self?.startCheck()
                }
            } catch {
                var rolledBack = false
                if let backup {
                    do {
                        try ConfigArchive.rollbackCore(
                            backup: backup,
                            configDir: configDir,
                            plan: plan,
                        )
                        rolledBack = true
                    } catch {
                        rolledBack = false
                    }
                }
                let detail = Self.importErrorMessage(error)
                let message: String
                if let backup {
                    message =
                        rolledBack
                        ? L10n.Setup.importFailedRolledBack(
                            message: detail,
                            backup: backup.path,
                        )
                        : L10n.Setup.importFailedRollbackFailed(
                            message: detail,
                            backup: backup.path,
                        )
                } else {
                    message = detail
                }
                DispatchQueue.main.async {
                    self?.error = message
                    self?.validating = false
                }
            }
        }
    }

    func startCheck(clearError: Bool = true, completion: (() -> Void)? = nil) {
        checking = true
        if clearError { error = nil }
        let config = currentConfig
        let configDir = configDir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var restoreError: String?
            if MemorySnapshotService.hasPending(configDir: configDir) {
                do {
                    let applied = Self.loadConfig(configDir)
                    _ = try MemorySnapshotService.restorePendingIfNeeded(
                        configDir: configDir,
                        config: applied,
                        log: { line in
                            DispatchQueue.main.async { self?.append(line) }
                        },
                    )
                    restoreError = nil
                } catch {
                    restoreError = Self.importErrorMessage(error)
                }
            }
            let items = SetupProbe.check(config: config, configDir: configDir)
            DispatchQueue.main.async {
                self?.items = items
                self?.checking = false
                if let restoreError {
                    self?.snapshotRestoreFailed = true
                    self?.error = restoreError
                } else if MemorySnapshotService.hasPending(configDir: configDir) == false {
                    self?.snapshotRestoreFailed = false
                }
                completion?()
            }
        }
    }

    func nextFromCheck() {
        step = missingInstallable.isEmpty ? .done : .install
    }

    func startInstall() {
        installing = true
        error = nil
        logLines = []
        append("installing \(missingInstallable.map(\.id.rawValue).joined(separator: ", "))")
        SetupInstaller.install(
            items: items,
            config: currentConfig,
            venvPython: PythonScriptRunner.pythonVenvPath,
            log: { [weak self] line in
                DispatchQueue.main.async { self?.append(line) }
            },
            completion: { [weak self] result in
                guard let self else { return }
                self.installing = false
                switch result {
                case .success:
                    self.startCheck()
                case .failure(let error):
                    self.startCheck(clearError: false)
                    self.error = error.localizedDescription
                }
            },
        )
    }

    func nextFromInstall() {
        guard !snapshotRestoreFailed else {
            error = L10n.Setup.snapshotMissing
            return
        }
        if allRequiredOK {
            step = .done
            return
        }
        startCheck(clearError: false) { [weak self] in
            guard let self else { return }
            if self.allRequiredOK {
                self.step = .done
            } else {
                self.error = L10n.Setup.installIncomplete(
                    items: self.missingRequired.map { self.itemTitle($0.id) }.joined(separator: "、"),
                )
            }
        }
    }

    func finish() {
        guard !snapshotRestoreFailed else {
            error = L10n.Setup.snapshotMissing
            return
        }
        onFinish()
    }

    private func append(_ line: String) {
        logLines.append(line)
        if logLines.count > 2000 {
            logLines.removeFirst(logLines.count - 2000)
        }
    }

    private nonisolated static func importErrorMessage(_ error: Error) -> String {
        guard let archiveError = error as? ArchiveError else {
            return error.localizedDescription
        }
        switch archiveError {
        case .snapshotMissing:
            return L10n.Setup.snapshotMissing
        case .snapshotInvalid(let detail):
            return L10n.Setup.snapshotInvalid(detail: detail)
        case .snapshotIncomplete(let detail):
            return L10n.Setup.snapshotIncomplete(detail: detail)
        case .snapshotEmbedderMismatch(let detail):
            return L10n.Setup.snapshotEmbedderMismatch(detail: detail)
        case .snapshotPointMismatch(let detail):
            return L10n.Setup.snapshotPointMismatch(detail: detail)
        case .snapshotFailed(let code, let detail):
            return L10n.Setup.snapshotFailed(code: code, detail: detail)
        default:
            return error.localizedDescription
        }
    }

    private nonisolated static func qdrantPath(in plan: ArchiveImportPlan) -> String {
        let file = plan.stagingDir.appendingPathComponent("config/config.yaml")
        guard let data = try? Data(contentsOf: file),
            let config = try? YAMLDecoder().decode(AppConfig.self, from: data)
        else { return "" }
        return config.mcp?.qdrantPath ?? ""
    }

    private nonisolated static func loadConfig(_ directory: URL) -> AppConfig {
        ConfigManager.readConfigOrDefault(in: directory)
    }
}
