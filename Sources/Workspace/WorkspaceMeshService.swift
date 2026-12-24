import Foundation

@MainActor
final class WorkspaceMeshService {
    static let meshRetryLimit = 30

    var isEnabledProvider: () -> Bool = { MeshGate.isEnabled }
    var portProvider: () -> Int = { MCPProcessManager.shared.currentPort }
    var onMessage: ((String, String) -> Void)?
    var onStateChanged: (() -> Void)?

    private let documentController: WorkspaceDocumentController
    private let runtime: WorkspaceMeshRuntime
    private let mesh: WorkspaceMeshCoordinator
    private let inboxWatcher: WorkspaceInboxWatcher
    private let protocolWatcher: WorkspaceProtocolWatcher
    private let meshRetryInterval: TimeInterval
    private(set) var inboxDirectories: [String: URL] = [:]
    private var meshRetry: Timer?
    private var statusWatch: Timer?
    private(set) var meshRetryAttempts = 0

    init(
        documentController: WorkspaceDocumentController,
        runtime: WorkspaceMeshRuntime,
        mesh: WorkspaceMeshCoordinator? = nil,
        inboxWatcher: WorkspaceInboxWatcher? = nil,
        protocolWatcher: WorkspaceProtocolWatcher? = nil,
        meshRetryInterval: TimeInterval = 2,
        startTimers: Bool = true,
    ) {
        self.documentController = documentController
        self.runtime = runtime
        self.mesh = mesh ?? WorkspaceMeshCoordinator()
        self.inboxWatcher = inboxWatcher ?? WorkspaceInboxWatcher()
        self.protocolWatcher =
            protocolWatcher ?? WorkspaceProtocolWatcher(controller: documentController)
        self.meshRetryInterval = meshRetryInterval
        self.mesh.onRegistered = { [weak self] _, _ in self?.syncInboxDirectories() }
        self.inboxWatcher.onMessage = { [weak self] serviceID, text in
            self?.onMessage?(serviceID, text)
        }
        self.protocolWatcher.onChanged = { [weak self] in
            self?.protocolsReloaded()
        }
        if startTimers {
            startScheduledTimers()
        }
    }

    func environment(for workspace: Workspace) -> [String: String] {
        guard MeshGate.isEnabled else { return [:] }
        var environment = ["MESH_SERVICE_ID": workspace.id]
        let port = MCPProcessManager.shared.currentPort
        if port > 0 {
            environment["MESH_GATEWAY_URL"] = HTTP.localBaseURL(port: port)
        }
        return environment
    }

    func refreshMesh() {
        let enabled = isEnabledProvider()
        let port = portProvider()
        let sessions = runtime.sessionSnapshot()
        let entries = documentController.workspaces.compactMap {
            workspace -> (workspace: Workspace, status: String, startCommand: String?)? in
            guard workspace.protocolConfig?.enabled != false else { return nil }
            let ready = isAgentRunning(workspace, sessions: sessions)
            let status =
                ready
                ? ProtocolConventions.DomainStatus.MeshService.ready
                : ProtocolConventions.DomainStatus.MeshService.offline
            return (workspace, status, runtime.effectiveStartCommand(for: workspace))
        }
        debugLog(
            "[Mesh] refresh enabled=\(enabled) port=\(port) count=\(entries.count)")
        mesh.sync(entries: entries, port: port, enabled: enabled)
        if !enabled {
            inboxDirectories = [:]
            inboxWatcher.stop()
            meshRetry?.invalidate()
            meshRetry = nil
            meshRetryAttempts = 0
            return
        }
        syncInboxDirectories()
        let pending = port <= 0 || mesh.endpoints.count < entries.count
        if pending, meshRetryAttempts < Self.meshRetryLimit {
            meshRetryAttempts += 1
            scheduleMeshRetry()
        } else {
            meshRetry?.invalidate()
            meshRetry = nil
            meshRetryAttempts = 0
        }
    }

    func syncInboxDirectories() {
        inboxDirectories = mesh.endpoints
        inboxWatcher.setDirectories(inboxDirectories)
    }

    func scheduleMeshRetry() {
        guard meshRetry == nil else { return }
        meshRetry = Timer.scheduledTimer(withTimeInterval: meshRetryInterval, repeats: true) {
            [weak self] _ in
            Task { @MainActor in self?.refreshMesh() }
        }
    }

    func reloadProtocolsFromDisk() {
        protocolWatcher.pollNow()
    }

    func handleMCPStateChanged(_ state: MCPProcessManager.State) {
        if state == .running || state == .degraded {
            refreshMesh()
        } else {
            meshRetry?.invalidate()
            meshRetry = nil
            mesh.stop()
            inboxDirectories = [:]
            inboxWatcher.stop()
        }
    }

    func stop() {
        meshRetry?.invalidate()
        meshRetry = nil
        protocolWatcher.stop()
        statusWatch?.invalidate()
        statusWatch = nil
        mesh.stop()
        inboxWatcher.stop()
    }

    private func startScheduledTimers() {
        protocolWatcher.start()
        statusWatch = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) {
            [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEnabledProvider() else { return }
                self.refreshMesh()
            }
        }
    }

    private func protocolsReloaded() {
        debugLog("[Mesh] protocols reloaded from disk")
        refreshMesh()
        onStateChanged?()
    }

    private func isAgentRunning(
        _ workspace: Workspace, sessions: WorkspaceMeshSessionSnapshot,
    ) -> Bool {
        MeshAgentState.isRunning(
            startCommand: runtime.effectiveStartCommand(for: workspace),
            mainSessionID: workspace.mainSessionID,
            live: sessions.live,
            foreground: sessions.foreground,
        )
    }
}
