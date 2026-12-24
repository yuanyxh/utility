import Foundation

@testable import utility

@MainActor
enum WorkspaceTestSupport {
    static func temporaryDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func store(in dir: URL) -> WorkspaceStore {
        WorkspaceStore(
            fileURL: dir.appendingPathComponent("workspaces.json"),
            sessionsURL: dir.appendingPathComponent("terminal-sessions.json"),
        )
    }

    static func sessionStore(in dir: URL) -> TerminalSessionStore {
        TerminalSessionStore(fileURL: dir.appendingPathComponent("terminal-sessions.json"))
    }

    static func controller(
        in dir: URL,
        document: WorkspaceDocument? = nil,
        sessions: [StoredTerminalSession] = [],
        load: Bool = true,
    ) throws -> WorkspaceDocumentController {
        let store = store(in: dir)
        if let document {
            try store.save(document)
        }
        let sessionStore = sessionStore(in: dir)
        if !sessions.isEmpty {
            sessionStore.save(sessions)
        }
        let controller = WorkspaceDocumentController(store: store, sessionStore: sessionStore)
        if load {
            controller.loadIfNeeded()
        }
        return controller
    }

    static func terminalConfig(
        maxSessions: Int = 20,
        restoreSessions: Bool = true,
    ) -> TerminalConfig {
        var config = TerminalConfig()
        config.fontSize = 12
        config.shell = "/bin/zsh"
        config.maxSessions = maxSessions
        config.restoreSessions = restoreSessions
        return config
    }
}

@MainActor
final class FakeWorkspaceTerminalBackend: TerminalBackendProtocol {
    struct PrepareCall {
        let id: String
        let cwd: String
        let shell: String
        let initialCommand: String?
        let environment: [String: String]
    }

    struct SendCall {
        let command: String
        let id: String
    }

    var calls: [String] = []
    var live: Set<String> = []
    var paths: [String: String] = [:]
    var foreground: [String: String] = [:]
    var prepareError: Error?
    var prepareCalls: [PrepareCall] = []
    var launchValue = TerminalLaunch(
        executable: "/usr/bin/true",
        arguments: [],
        workingDirectory: nil,
        environment: ["PATH=/usr/bin:/bin:/usr/sbin:/sbin"],
    )
    var sendResult = true
    var sendCalls: [SendCall] = []
    var startTapResult = true
    var logDirectory: URL

    init(logDirectory: URL = FileManager.default.temporaryDirectory) {
        self.logDirectory = logDirectory
    }

    func prepare(
        id: String, cwd: String, shell: String,
        initialCommand: String?, environment: [String: String],
    ) throws {
        calls.append("prepare:\(id)")
        prepareCalls.append(
            PrepareCall(
                id: id, cwd: cwd, shell: shell,
                initialCommand: initialCommand, environment: environment,
            ))
        if let prepareError { throw prepareError }
        live.insert(id)
    }

    func launch(id: String, cwd _: String, shell _: String) -> TerminalLaunch {
        calls.append("launch:\(id)")
        return launchValue
    }

    func kill(id: String) {
        calls.append("kill:\(id)")
        live.remove(id)
    }

    func liveIDs() -> Set<String> { live }

    func currentPaths() -> [String: String] { paths }

    func foregroundCommands() -> [String: String] { foreground }

    @discardableResult
    func sendCommand(_ command: String, to id: String) -> Bool {
        calls.append("send:\(id)")
        sendCalls.append(SendCall(command: command, id: id))
        return sendResult
    }

    func notificationLogPath(id: String) -> String {
        logDirectory.appendingPathComponent("\(id).log").path
    }

    @discardableResult
    func startNotificationTap(id: String) -> Bool {
        calls.append("tap.start:\(id)")
        return startTapResult
    }

    func stopNotificationTap(id: String) {
        calls.append("tap.stop:\(id)")
    }
}

@MainActor
final class FakeWorkspaceMeshRuntime: WorkspaceMeshRuntime {
    var workspaces: [Workspace] = []
    var snapshot = WorkspaceMeshSessionSnapshot(live: [], foreground: [:])
    var effectiveCommand: String? = "claude"
    var environmentValue: [String: String] = [:]
    var sendResult = true
    var sendCalls: [(command: String, sessionID: String)] = []
    var startResult = true
    var startCalls: [(serviceID: String, initialCommand: String)] = []
    var protocolChangedCount = 0
    var notifications: [(title: String, body: String)] = []
    var stateChangedCount = 0
    var sessionSnapshotCount = 0

    func sessionSnapshot() -> WorkspaceMeshSessionSnapshot {
        sessionSnapshotCount += 1
        return snapshot
    }

    func effectiveStartCommand(for _: Workspace) -> String? {
        effectiveCommand
    }

    func environment(for _: Workspace) -> [String: String] {
        environmentValue
    }

    @discardableResult
    func sendCommand(_ command: String, to sessionID: String) -> Bool {
        sendCalls.append((command: command, sessionID: sessionID))
        return sendResult
    }

    @discardableResult
    func startWorkspaceMainSession(serviceID: String, initialCommand: String) -> Bool {
        startCalls.append((serviceID: serviceID, initialCommand: initialCommand))
        return startResult
    }

    func protocolChanged() {
        protocolChangedCount += 1
    }

    func notify(title: String, body: String) {
        notifications.append((title: title, body: body))
    }

    func stateChanged() {
        stateChangedCount += 1
    }
}
