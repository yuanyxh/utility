import Cocoa

private final class WorkspaceMeshRuntimeAdapter: WorkspaceMeshRuntime {
    var workspacesProvider: () -> [Workspace] = { [] }
    var sessionSnapshotProvider: () -> WorkspaceMeshSessionSnapshot = {
        WorkspaceMeshSessionSnapshot(live: [], foreground: [:])
    }
    var effectiveStartCommandProvider: (Workspace) -> String? = { _ in nil }
    var environmentProvider: (Workspace) -> [String: String] = { _ in [:] }
    var sendCommandHandler: (String, String) -> Bool = { _, _ in false }
    var startWorkspaceMainSessionHandler: (String, String) -> Bool = { _, _ in false }
    var protocolChangedHandler: () -> Void = {}
    var notifyHandler: (String, String) -> Void = { _, _ in }
    var stateChangedHandler: () -> Void = {}

    var workspaces: [Workspace] { workspacesProvider() }

    func sessionSnapshot() -> WorkspaceMeshSessionSnapshot { sessionSnapshotProvider() }

    func effectiveStartCommand(for workspace: Workspace) -> String? {
        effectiveStartCommandProvider(workspace)
    }

    func environment(for workspace: Workspace) -> [String: String] {
        environmentProvider(workspace)
    }

    @discardableResult
    func sendCommand(_ command: String, to sessionID: String) -> Bool {
        sendCommandHandler(command, sessionID)
    }

    @discardableResult
    func startWorkspaceMainSession(serviceID: String, initialCommand: String) -> Bool {
        startWorkspaceMainSessionHandler(serviceID, initialCommand)
    }

    func protocolChanged() { protocolChangedHandler() }

    func notify(title: String, body: String) { notifyHandler(title, body) }

    func stateChanged() { stateChangedHandler() }
}

@MainActor
final class WorkspaceCoordinator {
    static let shared = WorkspaceCoordinator()

    weak var observer: WorkspaceStateObserving? {
        get { windowRouter.observer }
        set { windowRouter.observer = newValue }
    }

    private let documentController: WorkspaceDocumentController
    private let notificationPresenter: WorkspaceNotificationPresenter
    private let sessionRuntime: WorkspaceSessionRuntime
    private let windowRouter: WorkspaceWindowRouter
    private let meshService: WorkspaceMeshService
    private let meshCommandRouter: WorkspaceMeshCommandRouter
    private let meshRuntimeAdapter: WorkspaceMeshRuntimeAdapter?
    private let configProvider: () -> TerminalConfig
    private let workspaceConfigProvider: () -> WorkspaceConfig
    private let projectRegistry: WorkspaceProjectRegistry
    private var didSyncProjectRegistry = false
    private var lastOnlineWorkspaceIDs: Set<String> = []

    init(
        documentController: WorkspaceDocumentController? = nil,
        notificationPresenter: WorkspaceNotificationPresenter? = nil,
        sessionRuntime: WorkspaceSessionRuntime? = nil,
        windowRouter: WorkspaceWindowRouter? = nil,
        configProvider: @escaping () -> TerminalConfig = {
            ConfigManager.shared.config.terminal
        },
        workspaceConfigProvider: @escaping () -> WorkspaceConfig = {
            ConfigManager.shared.config.workspace
        },
        meshRuntime: WorkspaceMeshRuntime? = nil,
        startMeshTimers: Bool = true,
        subscribeEvents: Bool = true,
        projectRegistry: WorkspaceProjectRegistry = WorkspaceProjectRegistry(),
    ) {
        let documentController = documentController ?? WorkspaceDocumentController()
        let notificationPresenter = notificationPresenter ?? WorkspaceNotificationPresenter()
        let windowRouter = windowRouter ?? WorkspaceWindowRouter()
        self.documentController = documentController
        self.notificationPresenter = notificationPresenter
        self.windowRouter = windowRouter
        self.configProvider = configProvider
        self.workspaceConfigProvider = workspaceConfigProvider
        self.projectRegistry = projectRegistry
        self.sessionRuntime =
            sessionRuntime
            ?? WorkspaceSessionRuntime(
                documentController: documentController,
                notificationPresenter: notificationPresenter,
                configProvider: configProvider,
            )
        if let meshRuntime {
            self.meshRuntimeAdapter = nil
            self.meshService = WorkspaceMeshService(
                documentController: documentController,
                runtime: meshRuntime,
                startTimers: startMeshTimers,
            )
            self.meshCommandRouter = WorkspaceMeshCommandRouter(runtime: meshRuntime)
        } else {
            let adapter = WorkspaceMeshRuntimeAdapter()
            self.meshRuntimeAdapter = adapter
            self.meshService = WorkspaceMeshService(
                documentController: documentController,
                runtime: adapter,
                startTimers: startMeshTimers,
            )
            self.meshCommandRouter = WorkspaceMeshCommandRouter(runtime: adapter)
        }
        configure(subscribeEvents: subscribeEvents)
    }

    var state: WorkspaceState {
        ensureLoaded()
        var summaries: [WorkspaceSessionSummary] = []
        if let workspace = documentController.selectedWorkspace {
            if let main = workspace.mainSessionID {
                summaries.append(summary(id: main, role: .main, workspace: workspace))
            }
            for sub in workspace.subSessionIDs {
                summaries.append(summary(id: sub, role: .sub, workspace: workspace))
            }
        }
        let online = onlineWorkspaceIDs()
        lastOnlineWorkspaceIDs = online
        return WorkspaceState(
            document: documentController.document,
            sessions: summaries,
            mainView: sessionRuntime.mountedMainSession?.view,
            subView: sessionRuntime.mountedSubSession?.view,
            onlineWorkspaceIDs: online,
        )
    }

    private func onlineWorkspaceIDs() -> Set<String> {
        let foreground = sessionRuntime.foregroundCommands()
        guard !foreground.isEmpty else { return [] }
        let live = Set(foreground.keys)
        return Set(
            documentController.workspaces.compactMap { workspace in
                let running = MeshAgentState.isRunning(
                    startCommand: effectiveStartCommand(for: workspace),
                    mainSessionID: workspace.mainSessionID,
                    live: live,
                    foreground: foreground,
                )
                return running ? workspace.id : nil
            },
        )
    }

    private func refreshOnlineStateIfChanged() {
        let current = onlineWorkspaceIDs()
        guard current != lastOnlineWorkspaceIDs else { return }
        lastOnlineWorkspaceIDs = current
        notifyObserver()
    }

    func showWindow() {
        windowRouter.showWindow()
    }

    func toggleWindow() {
        windowRouter.toggleWindow()
    }

    func restoreIfNeeded() {
        ensureLoaded()
        guard !documentController.didRestore else { return }
        guard configProvider().restoreSessions else {
            documentController.markRestored()
            notifyObserver()
            return
        }
        // Leave didRestore false so a later call retries once tmux is available.
        guard let backend = sessionRuntime.resolvedBackend() else { return }
        let plan = WorkspaceRestorePlan(
            document: documentController.document, liveIDs: backend.liveIDs())
        documentController.apply(restorePlan: plan)
        persist()
        sessionRuntime.mountSelectedWorkspace()
        sessionRuntime.syncNotificationTaps()
        meshService.refreshMesh()
    }

    func shutdown() {
        guard documentController.didLoad else { return }
        debugLog("[Shutdown] workspace.shutdown start")
        sessionRuntime.isShuttingDown = true
        documentController.isShuttingDown = true
        sessionRuntime.notificationTap.stopAll()
        debugLog("[Shutdown] notify taps stopped")
        persist()
        debugLog("[Shutdown] workspace persisted")
        sessionRuntime.detachMountedSessions(keepNotificationTap: false)
        debugLog("[Shutdown] sessions detached")
        meshService.stop()
        debugLog("[Shutdown] mesh stopped")
        sessionRuntime.stopPathPolling()
        debugLog("[Shutdown] workspace.shutdown done")
    }

    @discardableResult
    func createWorkspace(path: String) -> Workspace? {
        createWorkspaces(paths: [path]).first
    }

    @discardableResult
    func createWorkspaces(paths: [String]) -> [Workspace] {
        ensureLoaded()
        var created: [Workspace] = []
        var rejected = 0
        for path in paths {
            if let workspace = documentController.createWorkspace(path: path) {
                created.append(workspace)
            } else {
                rejected += 1
                debugLog(
                    "[Workspace] duplicate path rejected path=\(Workspace.standardizedPath(path))",
                )
            }
        }
        if rejected > 0 {
            notificationPresenter.notify(
                title: L10n.Workspace.create, body: L10n.Workspace.duplicatePath,
            )
        }
        guard !created.isEmpty else { return [] }
        persist()
        for workspace in created {
            registerProject(for: workspace)
        }
        sessionRuntime.mountSelectedWorkspace()
        meshService.refreshMesh()
        return created
    }

    @discardableResult
    func reorderWorkspaces(ids: [String]) -> Bool {
        ensureLoaded()
        guard documentController.reorderWorkspaces(ids: ids) else { return false }
        persist()
        notifyObserver()
        return true
    }

    @discardableResult
    func renameWorkspace(id: String, name: String) -> Bool {
        ensureLoaded()
        guard documentController.renameWorkspace(id: id, name: name) else { return false }
        persist()
        notifyObserver()
        meshService.refreshMesh()
        return true
    }

    func removeWorkspace(id: String) {
        ensureLoaded()
        guard let workspace = documentController.workspace(id: id) else { return }
        sessionRuntime.detachMountedSessions(keepNotificationTap: false)
        for sessionID in documentController.sessionIDs(in: workspace) {
            sessionRuntime.notificationTap.stop(id: sessionID)
            sessionRuntime.kill(id: sessionID)
        }
        documentController.removeWorkspace(id: id)
        persist()
        unregisterProject(id: workspace.id)
        syncProjectRegistry()
        sessionRuntime.mountSelectedWorkspace()
        meshService.refreshMesh()
    }

    func selectWorkspace(id: String) {
        selectWorkspace(id: id, initialCommand: nil)
    }

    func updateLayout(_ layout: WindowLayout) {
        ensureLoaded()
        documentController.updateLayout(layout)
        persist()
    }

    @discardableResult
    func addSubSession() -> TerminalSession? {
        ensureLoaded()
        guard let workspace = documentController.selectedWorkspace else { return nil }
        guard let backend = sessionRuntime.resolvedBackend() else {
            sessionRuntime.reportMissingTmux()
            return nil
        }
        guard documentController.document.sessionCount < sessionRuntime.maxSessions else {
            notificationPresenter.notify(
                title: L10n.Terminal.limitTitle,
                body: L10n.Terminal.limitBody(count: sessionRuntime.maxSessions),
            )
            return nil
        }
        let id = WorkspaceSessionRuntime.newSessionID()
        guard
            let session = sessionRuntime.startSession(
                id: id, cwd: workspace.path, title: workspace.name,
                createdAt: Date(), backend: backend, tmuxExists: false,
            )
        else { return nil }
        documentController.appendSubSession(id: id, to: workspace.id)
        sessionRuntime.appendMountedSession(session)
        persist()
        notifyObserver()
        return session
    }

    func selectSubSession(id: String) {
        ensureLoaded()
        guard let workspace = documentController.selectedWorkspace,
            workspace.subSessionIDs.contains(id)
        else { return }
        guard sessionRuntime.mountedSession(id: id) == nil else {
            documentController.selectSubSession(id: id)
            persist()
            notifyObserver()
            return
        }
        sessionRuntime.detachMountedSubSessions()
        documentController.selectSubSession(id: id)
        _ = sessionRuntime.ensureSubSession(id: id, workspace: workspace)
        persist()
        notifyObserver()
    }

    func closeSubSession(id: String) {
        ensureLoaded()
        guard documentController.workspace(containingSubSession: id) != nil else { return }
        sessionRuntime.kill(id: id)
        sessionRuntime.detachMountedSessions(keepNotificationTap: false) { $0.id == id }
        sessionRuntime.notificationTap.stop(id: id)
        documentController.closeSubSession(id: id)
        persist()
        notifyObserver()
    }

    private func selectWorkspace(id: String, initialCommand: String?) {
        ensureLoaded()
        guard documentController.workspace(id: id) != nil else { return }
        guard
            id != documentController.document.selectedWorkspaceID
                || sessionRuntime.mountedSessions.isEmpty
        else { return }
        sessionRuntime.detachMountedSessions()
        documentController.selectWorkspace(id: id)
        persist()
        sessionRuntime.mountSelectedWorkspace(initialCommand: initialCommand)
    }

    private func reveal(sessionID: String) {
        ensureLoaded()
        guard let workspace = documentController.workspace(containingSession: sessionID) else {
            return
        }
        selectWorkspace(id: workspace.id)
        if workspace.subSessionIDs.contains(sessionID) {
            selectSubSession(id: sessionID)
        }
        notifyObserver()
    }

    @discardableResult
    private func startWorkspaceMainSession(serviceID: String, initialCommand: String) -> Bool {
        ensureLoaded()
        guard let backend = sessionRuntime.resolvedBackend() else {
            return false
        }
        let live = Set(backend.liveIDs())
        dropDeadMainSession(serviceID: serviceID, live: live)
        selectWorkspace(id: serviceID, initialCommand: initialCommand)
        if let latest = documentController.workspace(id: serviceID) {
            _ = sessionRuntime.ensureMainSession(
                workspace: latest, initialCommand: initialCommand,
            )
        }
        return true
    }

    private func dropDeadMainSession(serviceID: String, live: Set<String>) {
        guard
            let workspace = documentController.workspace(id: serviceID),
            let mainID = workspace.mainSessionID,
            !live.contains(mainID)
        else { return }
        sessionRuntime.detachMountedSessions(keepNotificationTap: false) { $0.id == mainID }
        documentController.setMainSessionID(nil, for: serviceID)
    }

    private func effectiveStartCommand(for workspace: Workspace) -> String? {
        WorkspaceProtocolConfig.resolvedStartCommand(
            own: workspace.protocolConfig?.startCommand,
            fallback: workspaceConfigProvider().agentCli,
        )
    }

    private func configure(subscribeEvents: Bool) {
        windowRouter.stateProvider = { [weak self] in
            self?.state
                ?? WorkspaceState(
                    document: WorkspaceDocument(), sessions: [], mainView: nil, subView: nil)
        }
        windowRouter.restoreHandler = { [weak self] in self?.restoreIfNeeded() }
        windowRouter.mountHandler = { [weak self] in
            self?.sessionRuntime.mountSelectedWorkspace()
        }
        windowRouter.onSelectWorkspace = { [weak self] id in self?.selectWorkspace(id: id) }
        windowRouter.onCreateWorkspace = { [weak self] paths in
            _ = self?.createWorkspaces(paths: paths)
        }
        windowRouter.onRenameWorkspace = { [weak self] id, name in
            _ = self?.renameWorkspace(id: id, name: name)
        }
        windowRouter.onRemoveWorkspace = { [weak self] id in self?.removeWorkspace(id: id) }
        windowRouter.onReorderWorkspace = { [weak self] ids in
            _ = self?.reorderWorkspaces(ids: ids)
        }
        windowRouter.onRefreshRequested = { [weak self] in self?.notifyObserver() }
        windowRouter.onAddSubSession = { [weak self] in _ = self?.addSubSession() }
        windowRouter.onSelectSubSession = { [weak self] id in self?.selectSubSession(id: id) }
        windowRouter.onCloseSubSession = { [weak self] id in self?.closeSubSession(id: id) }
        windowRouter.onLayoutChanged = { [weak self] layout in self?.updateLayout(layout) }
        windowRouter.onWindowCreated = { [weak self] controller in
            self?.sessionRuntime.viewSize = { [weak controller] in
                controller?.terminalContentSize ?? NSSize(width: 760, height: 520)
            }
            self?.sessionRuntime.isWindowVisible = { [weak controller] in
                controller?.window?.isVisible == true
            }
        }
        notificationPresenter.isSessionFocused = { [weak self] sessionID in
            guard let self else { return false }
            return self.sessionRuntime.isSessionFocused(
                sessionID: sessionID, window: self.windowRouter.window,
            )
        }
        notificationPresenter.sessionTitle = { [weak self] sessionID in
            self?.sessionRuntime.title(for: sessionID, fallback: L10n.Terminal.notifyTitle)
                ?? L10n.Terminal.notifyTitle
        }
        sessionRuntime.environmentProvider = { [weak self] workspace in
            self?.meshService.environment(for: workspace) ?? [:]
        }
        sessionRuntime.onStateChanged = { [weak self] in self?.notifyObserver() }
        sessionRuntime.onPoll = { [weak self] in self?.refreshOnlineStateIfChanged() }
        meshService.onMessage = { [weak self] serviceID, text in
            self?.meshCommandRouter.handleMeshMessage(serviceID: serviceID, text: text)
        }
        meshService.onStateChanged = { [weak self] in self?.notifyObserver() }
        if let adapter = meshRuntimeAdapter {
            adapter.workspacesProvider = { [weak self] in
                self?.documentController.workspaces ?? []
            }
            adapter.sessionSnapshotProvider = { [weak self] in
                self?.sessionRuntime.meshSessionSnapshot()
                    ?? WorkspaceMeshSessionSnapshot(live: [], foreground: [:])
            }
            adapter.effectiveStartCommandProvider = { [weak self] workspace in
                self?.effectiveStartCommand(for: workspace)
            }
            adapter.environmentProvider = { [weak self] workspace in
                self?.meshService.environment(for: workspace) ?? [:]
            }
            adapter.sendCommandHandler = { [weak self] command, sessionID in
                self?.sessionRuntime.sendCommand(command, to: sessionID) ?? false
            }
            adapter.startWorkspaceMainSessionHandler = { [weak self] serviceID, command in
                self?.startWorkspaceMainSession(serviceID: serviceID, initialCommand: command)
                    ?? false
            }
            adapter.protocolChangedHandler = { [weak self] in
                self?.meshService.refreshMesh()
            }
            adapter.notifyHandler = { [weak self] title, body in
                self?.notificationPresenter.notify(title: title, body: body)
            }
            adapter.stateChangedHandler = { [weak self] in self?.notifyObserver() }
        }
        if subscribeEvents {
            EventBus.shared.subscribe(AppEvent.terminalOpenSession) { [weak self] id in
                Task { @MainActor in self?.reveal(sessionID: id) }
            }
            EventBus.shared.subscribe(AppEvent.mcpStateChanged) { [weak self] raw in
                let state = MCPProcessManager.State(rawValue: raw) ?? .stopped
                Task { @MainActor in self?.meshService.handleMCPStateChanged(state) }
            }
        }
    }

    private func ensureLoaded() {
        documentController.loadIfNeeded()
        sessionRuntime.startPathPolling()
        guard !didSyncProjectRegistry else { return }
        if syncProjectRegistry() {
            didSyncProjectRegistry = true
        }
    }

    private func persist() {
        documentController.persist(mountedSessions: sessionRuntime.mountedSessions)
    }

    @discardableResult
    private func syncProjectRegistry() -> Bool {
        do {
            try projectRegistry.sync(workspaces: documentController.workspaces)
            return true
        } catch {
            debugLog("[Workspace] project registry sync failed: \(error.localizedDescription)")
            return false
        }
    }

    private func registerProject(for workspace: Workspace) {
        do {
            try projectRegistry.sync(workspaces: [workspace])
        } catch {
            debugLog("[Workspace] project register failed: \(error.localizedDescription)")
        }
    }

    private func unregisterProject(id: String) {
        do {
            try projectRegistry.unregister(workspaceID: id)
        } catch {
            debugLog("[Workspace] project unregister failed: \(error.localizedDescription)")
        }
    }

    private func summary(
        id: String, role: TerminalRole, workspace: Workspace,
    ) -> WorkspaceSessionSummary {
        let mounted = sessionRuntime.mountedSession(id: id)
        return WorkspaceSessionSummary(
            id: id,
            title: mounted?.title ?? sessionRuntime.title(for: id, fallback: workspace.name),
            cwd: mounted?.cwd ?? sessionRuntime.cwd(for: id, fallback: workspace.path),
            role: role,
        )
    }

    private func notifyObserver() {
        observer?.workspaceStateDidChange(self)
    }
}
