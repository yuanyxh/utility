import Cocoa

@MainActor
final class WorkspaceSessionRuntime {
    let notificationTap: TmuxNotificationTap

    private let documentController: WorkspaceDocumentController
    private let notificationPresenter: WorkspaceNotificationPresenter
    private let backendProvider: () -> TerminalBackendProtocol?
    private let configProvider: () -> TerminalConfig
    private var backend: TerminalBackendProtocol?
    private var pathTimer: Timer?
    private var didReportMissingTmux = false

    private(set) var mountedSessions: [TerminalSession] = []
    var viewSize: () -> NSSize = { NSSize(width: 760, height: 520) }
    var isWindowVisible: () -> Bool = { false }
    var isShuttingDown = false
    var environmentProvider: (Workspace) -> [String: String] = { _ in [:] }
    var onStateChanged: (() -> Void)?
    var onPoll: (() -> Void)?

    init(
        documentController: WorkspaceDocumentController,
        notificationPresenter: WorkspaceNotificationPresenter,
        backendProvider: @escaping () -> TerminalBackendProtocol? = {
            TmuxBackend.makeIfAvailable()
        },
        notificationTap: TmuxNotificationTap? = nil,
        configProvider: @escaping () -> TerminalConfig = {
            ConfigManager.shared.config.terminal
        },
        viewSize: @escaping () -> NSSize = { NSSize(width: 760, height: 520) },
    ) {
        self.documentController = documentController
        self.notificationPresenter = notificationPresenter
        self.backendProvider = backendProvider
        self.notificationTap = notificationTap ?? TmuxNotificationTap(backend: TmuxBackend())
        self.configProvider = configProvider
        self.viewSize = viewSize
        self.notificationTap.onNotification = { [weak self] sessionID, title, body in
            self?.notificationPresenter.handle(sessionID: sessionID, title: title, body: body)
        }
    }

    var maxSessions: Int {
        configProvider().maxSessions
    }

    var mountedMainSession: TerminalSession? {
        guard let mainID = documentController.selectedWorkspace?.mainSessionID else { return nil }
        return mountedSession(id: mainID)
    }

    var mountedSubSession: TerminalSession? {
        guard let subID = documentController.selectedWorkspace?.selectedSubSessionID else {
            return nil
        }
        return mountedSession(id: subID)
    }

    func mountedSession(id: String) -> TerminalSession? {
        mountedSessions.first { $0.id == id }
    }

    func resolvedBackend() -> TerminalBackendProtocol? {
        if let backend { return backend }
        guard let resolved = backendProvider() else {
            debugLog("[Workspace] tmux unavailable")
            return nil
        }
        backend = resolved
        return resolved
    }

    func liveIDs() -> Set<String> {
        resolvedBackend()?.liveIDs() ?? []
    }

    func foregroundCommands() -> [String: String] {
        resolvedBackend()?.foregroundCommands() ?? [:]
    }

    func meshSessionSnapshot() -> WorkspaceMeshSessionSnapshot {
        guard let backend = resolvedBackend() else {
            return WorkspaceMeshSessionSnapshot(live: [], foreground: [:])
        }
        return WorkspaceMeshSessionSnapshot(
            live: Set(backend.liveIDs()),
            foreground: backend.foregroundCommands(),
        )
    }

    @discardableResult
    func sendCommand(_ command: String, to id: String) -> Bool {
        resolvedBackend()?.sendCommand(command, to: id) ?? false
    }

    func kill(id: String) {
        backend?.kill(id: id)
    }

    func startPathPolling() {
        guard pathTimer == nil else { return }
        pathTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshWorkingDirectories() }
        }
    }

    func stopPathPolling() {
        pathTimer?.invalidate()
        pathTimer = nil
    }

    func refreshWorkingDirectories() {
        guard let backend, isWindowVisible() else { return }
        let paths = backend.currentPaths()
        for session in mountedSessions {
            guard let path = paths[session.id], path != session.cwd else { continue }
            session.cwd = path
            onStateChanged?()
        }
        onPoll?()
    }

    func mountSelectedWorkspace(initialCommand: String? = nil) {
        documentController.loadIfNeeded()
        guard let workspace = documentController.selectedWorkspace else {
            onStateChanged?()
            return
        }
        _ = ensureMainSession(workspace: workspace, initialCommand: initialCommand)
        if let subID = workspace.selectedSubSessionID ?? workspace.subSessionIDs.first {
            _ = ensureSubSession(id: subID, workspace: workspace)
        }
        onStateChanged?()
    }

    func syncNotificationTaps() {
        guard let backend else { return }
        let live = backend.liveIDs()
        let mounted = Set(mountedSessions.map(\.id))
        for workspace in documentController.document.workspaces {
            for id in documentController.sessionIDs(in: workspace)
            where live.contains(id) && !mounted.contains(id) {
                notificationTap.start(id: id)
            }
        }
    }

    @discardableResult
    func ensureMainSession(
        workspace: Workspace, initialCommand: String? = nil,
    ) -> TerminalSession? {
        guard
            documentController.document.workspaces.contains(where: {
                $0.id == workspace.id
            })
        else { return nil }
        if let mounted = mountedMainSession { return mounted }
        guard let backend = resolvedBackend() else {
            reportMissingTmux()
            return nil
        }
        let live = backend.liveIDs()
        if let mainID = workspace.mainSessionID, live.contains(mainID) {
            guard
                let session = startSession(
                    id: mainID, cwd: cwd(for: mainID, fallback: workspace.path),
                    title: title(for: mainID, fallback: workspace.name),
                    createdAt: createdAt(for: mainID, fallback: workspace.createdAt),
                    backend: backend, tmuxExists: true,
                )
            else { return nil }
            mountedSessions.append(session)
            return session
        }
        guard documentController.document.sessionCount < maxSessions else {
            notificationPresenter.notify(
                title: L10n.Terminal.limitTitle,
                body: L10n.Terminal.limitBody(count: maxSessions),
            )
            return nil
        }
        let id = Self.newSessionID()
        documentController.setMainSessionID(id, for: workspace.id)
        guard
            let session = startSession(
                id: id, cwd: workspace.path, title: workspace.name, createdAt: Date(),
                backend: backend, tmuxExists: false,
                initialCommand: initialCommand,
                environment: environmentProvider(workspace),
            )
        else { return nil }
        mountedSessions.append(session)
        return session
    }

    @discardableResult
    func ensureSubSession(id: String, workspace: Workspace) -> TerminalSession? {
        if let mounted = mountedSession(id: id) { return mounted }
        guard let backend = resolvedBackend() else {
            reportMissingTmux()
            return nil
        }
        let live = backend.liveIDs()
        guard live.contains(id) else { return nil }
        guard
            let session = startSession(
                id: id, cwd: cwd(for: id, fallback: workspace.path),
                title: title(for: id, fallback: workspace.name),
                createdAt: createdAt(for: id, fallback: workspace.createdAt),
                backend: backend, tmuxExists: true,
            )
        else { return nil }
        mountedSessions.append(session)
        return session
    }

    @discardableResult
    func startSession(
        id: String, cwd: String, title: String, createdAt: Date,
        backend: TerminalBackendProtocol, tmuxExists: Bool,
        initialCommand: String? = nil, environment: [String: String] = [:],
    ) -> TerminalSession? {
        let config = configProvider()
        let shell = TerminalShell.resolvedShell(configured: config.shell)
        notificationTap.stop(id: id)
        if !tmuxExists {
            do {
                try backend.prepare(
                    id: id, cwd: cwd, shell: shell,
                    initialCommand: initialCommand, environment: environment,
                )
            } catch {
                notificationPresenter.notify(
                    title: L10n.Terminal.startFailed, body: error.localizedDescription,
                )
                return nil
            }
        }
        let session = TerminalSession(
            id: id, title: title, cwd: cwd, shell: shell,
            fontSize: config.fontSize, createdAt: createdAt,
        )
        wire(session)
        session.view.frame = NSRect(origin: .zero, size: viewSize())
        do {
            try session.start(launch: backend.launch(id: id, cwd: cwd, shell: shell))
        } catch {
            if !tmuxExists { backend.kill(id: id) }
            notificationPresenter.notify(
                title: L10n.Terminal.startFailed, body: error.localizedDescription,
            )
            return nil
        }
        return session
    }

    func appendMountedSession(_ session: TerminalSession) {
        mountedSessions.append(session)
    }

    func detachMountedSessions(
        keepNotificationTap: Bool = true,
        matching predicate: (TerminalSession) -> Bool = { _ in true },
    ) {
        let removed = mountedSessions.filter(predicate)
        for session in removed {
            if isShuttingDown { debugLog("[Shutdown] terminate \(session.id)") }
            session.terminate()
            if isShuttingDown { debugLog("[Shutdown] terminated \(session.id)") }
            session.view.removeFromSuperview()
            if keepNotificationTap { notificationTap.start(id: session.id) }
        }
        mountedSessions.removeAll(where: predicate)
    }

    func detachMountedSubSessions() {
        let subIDs = Set(documentController.selectedWorkspace?.subSessionIDs ?? [])
        detachMountedSessions { subIDs.contains($0.id) }
    }

    func wire(_ session: TerminalSession) {
        session.onNotification = { [weak self] session, title, body in
            self?.notificationPresenter.handle(session: session, title: title, body: body)
        }
        session.onExit = { [weak self] session in
            guard let self else { return }
            if !isShuttingDown {
                backend?.kill(id: session.id)
            }
            documentController.removeReference(to: session.id)
            notificationTap.stop(id: session.id)
            detachMountedSessions(keepNotificationTap: false) { $0.id == session.id }
            documentController.persist(mountedSessions: mountedSessions)
            onStateChanged?()
        }
        session.onTitleChange = { [weak self] session in
            self?.documentController.updateStoredTitle(session)
            self?.onStateChanged?()
        }
    }

    func cwd(for id: String, fallback: String) -> String {
        mountedSession(id: id)?.cwd ?? documentController.cwd(for: id, fallback: fallback)
    }

    func title(for id: String, fallback: String) -> String {
        mountedSession(id: id)?.title ?? documentController.title(for: id, fallback: fallback)
    }

    func createdAt(for id: String, fallback: Date) -> Date {
        documentController.createdAt(for: id, fallback: fallback)
    }

    func isSessionFocused(sessionID: String, window: NSWindow?) -> Bool {
        guard NSApplication.shared.isActive,
            let window, window.isKeyWindow,
            let session = mountedSession(id: sessionID)
        else { return false }
        var responder = window.firstResponder
        while let current = responder {
            if current === session.view { return true }
            responder = current.nextResponder
        }
        return false
    }

    func reportMissingTmux() {
        guard !didReportMissingTmux else { return }
        didReportMissingTmux = true
        notificationPresenter.notify(
            title: L10n.Terminal.tmuxMissingTitle, body: L10n.Terminal.tmuxMissingBody,
        )
    }

    static func newSessionID() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
    }
}
