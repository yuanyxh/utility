import XCTest

@testable import utility

@MainActor
final class WorkspaceSessionRuntimeTests: XCTestCase {
    private func makeDir() -> URL {
        let dir = WorkspaceTestSupport.temporaryDirectory()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeRuntime(
        controller: WorkspaceDocumentController,
        presenter: WorkspaceNotificationPresenter? = nil,
        backend: FakeWorkspaceTerminalBackend,
        tap: TmuxNotificationTap? = nil,
    ) -> WorkspaceSessionRuntime {
        let notificationPresenter = presenter ?? WorkspaceNotificationPresenter()
        let notificationTap = tap ?? TmuxNotificationTap(backend: backend)
        return WorkspaceSessionRuntime(
            documentController: controller,
            notificationPresenter: notificationPresenter,
            backendProvider: { backend },
            notificationTap: notificationTap,
            configProvider: { WorkspaceTestSupport.terminalConfig() },
            viewSize: { NSSize(width: 800, height: 600) },
        )
    }

    func testStartSessionStopsTapThenPreparesThenLaunches() {
        let dir = makeDir()
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let controller = try! WorkspaceTestSupport.controller(in: dir, load: false)
        let tap = TmuxNotificationTap(backend: backend)
        let runtime = makeRuntime(controller: controller, backend: backend, tap: tap)
        tap.start(id: "s1")
        backend.calls.removeAll()

        let session = runtime.startSession(
            id: "s1", cwd: dir.path, title: "Terminal",
            createdAt: Date(timeIntervalSince1970: 100), backend: backend, tmuxExists: false,
            initialCommand: "echo hi", environment: ["A": "1"],
        )

        XCTAssertNotNil(session)
        XCTAssertEqual(
            Array(backend.calls.prefix(3)), ["tap.stop:s1", "prepare:s1", "launch:s1"])
        let prepare = backend.prepareCalls.last
        XCTAssertEqual(prepare?.id, "s1")
        XCTAssertEqual(prepare?.cwd, dir.path)
        XCTAssertEqual(prepare?.shell, "/bin/zsh")
        XCTAssertEqual(prepare?.initialCommand, "echo hi")
        XCTAssertEqual(prepare?.environment, ["A": "1"])
        XCTAssertEqual(session?.view.frame.size, NSSize(width: 800, height: 600))
        session?.terminate()
        tap.stopAll()
    }

    func testEnsureMainSessionUsesExplicitInitialCommand() {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [Workspace(id: "ws-1", name: "proj", path: dir.path)],
        )
        let controller = try! WorkspaceTestSupport.controller(in: dir, document: document)
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let runtime = makeRuntime(controller: controller, backend: backend)
        runtime.environmentProvider = { _ in ["MESH_SERVICE_ID": "ws-1"] }
        let workspace = controller.workspace(id: "ws-1")!

        let session = runtime.ensureMainSession(
            workspace: workspace, initialCommand: "claude --continue",
        )

        XCTAssertNotNil(session)
        XCTAssertEqual(backend.prepareCalls.last?.initialCommand, "claude --continue")
        XCTAssertEqual(backend.prepareCalls.last?.environment, ["MESH_SERVICE_ID": "ws-1"])
        let mainID = controller.workspace(id: "ws-1")?.mainSessionID
        XCTAssertEqual(mainID, session?.id)
        XCTAssertEqual(runtime.mountedSessions.map(\.id), [mainID])
        XCTAssertTrue(runtime.ensureMainSession(workspace: workspace) === session)
        runtime.detachMountedSessions(keepNotificationTap: false)
        session?.terminate()
    }

    func testDetachMountedSessionsKeepsOrStopsNotificationTap() {
        let dir = makeDir()
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let controller = try! WorkspaceTestSupport.controller(in: dir, load: false)
        let runtime = makeRuntime(controller: controller, backend: backend)
        let first = TerminalSession(
            id: "s1", title: "one", cwd: dir.path, shell: "/bin/zsh", fontSize: 12,
        )
        runtime.appendMountedSession(first)
        backend.calls.removeAll()

        runtime.detachMountedSessions(keepNotificationTap: true)

        XCTAssertTrue(runtime.mountedSessions.isEmpty)
        XCTAssertTrue(backend.calls.contains("tap.start:s1"))
        XCTAssertTrue(backend.calls.contains("tap.stop:s1"))

        let second = TerminalSession(
            id: "s2", title: "two", cwd: dir.path, shell: "/bin/zsh", fontSize: 12,
        )
        runtime.appendMountedSession(second)
        backend.calls.removeAll()
        runtime.detachMountedSessions(keepNotificationTap: false)
        XCTAssertTrue(runtime.mountedSessions.isEmpty)
        XCTAssertFalse(backend.calls.contains("tap.start:s2"))
        runtime.notificationTap.stopAll()
    }

    func testDetachMountedSubSessionsKeepsMainSession() {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(
                    id: "ws-1", name: "proj", path: dir.path, mainSessionID: "m1",
                    subSessionIDs: ["s1", "s2"], selectedSubSessionID: "s1",
                )
            ],
        )
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let controller = try! WorkspaceTestSupport.controller(in: dir, document: document)
        let runtime = makeRuntime(controller: controller, backend: backend)
        let main = TerminalSession(
            id: "m1", title: "main", cwd: dir.path, shell: "/bin/zsh", fontSize: 12,
        )
        let sub = TerminalSession(
            id: "s1", title: "sub", cwd: dir.path, shell: "/bin/zsh", fontSize: 12,
        )
        runtime.appendMountedSession(main)
        runtime.appendMountedSession(sub)

        runtime.detachMountedSubSessions()

        XCTAssertEqual(runtime.mountedSessions.map(\.id), ["m1"])
        runtime.detachMountedSessions(keepNotificationTap: false)
    }

    func testRefreshWorkingDirectoriesOnlyWhenWindowVisible() {
        let dir = makeDir()
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let controller = try! WorkspaceTestSupport.controller(in: dir, load: false)
        let runtime = makeRuntime(controller: controller, backend: backend)
        _ = runtime.resolvedBackend()
        let session = TerminalSession(
            id: "s1", title: "one", cwd: "/old", shell: "/bin/zsh", fontSize: 12,
        )
        runtime.appendMountedSession(session)
        backend.paths["s1"] = "/new"
        runtime.isWindowVisible = { true }
        var changes = 0
        var polls = 0
        runtime.onStateChanged = { changes += 1 }
        runtime.onPoll = { polls += 1 }

        runtime.refreshWorkingDirectories()
        XCTAssertEqual(session.cwd, "/new")
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(polls, 1)

        backend.paths["s1"] = "/newer"
        runtime.isWindowVisible = { false }
        runtime.refreshWorkingDirectories()
        XCTAssertEqual(session.cwd, "/new")
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(polls, 1)
    }

    func testSessionExitKillsRemovesAndPersists() {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(
                    id: "ws-1", name: "proj", path: dir.path, mainSessionID: "s1")
            ],
        )
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        let controller = try! WorkspaceTestSupport.controller(in: dir, document: document)
        let runtime = makeRuntime(controller: controller, backend: backend)
        _ = runtime.resolvedBackend()
        let session = TerminalSession(
            id: "s1", title: "one", cwd: dir.path, shell: "/bin/zsh", fontSize: 12,
        )
        runtime.appendMountedSession(session)
        runtime.wire(session)
        var changes = 0
        runtime.onStateChanged = { changes += 1 }
        backend.calls.removeAll()

        session.onExit?(session)

        XCTAssertTrue(backend.calls.contains("kill:s1"))
        XCTAssertNil(controller.workspace(id: "ws-1")?.mainSessionID)
        XCTAssertTrue(runtime.mountedSessions.isEmpty)
        XCTAssertEqual(changes, 1)
    }

    func testMissingBackendReportsTmuxOnceAndLeavesMainUnset() {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [Workspace(id: "ws-1", name: "proj", path: dir.path)],
        )
        let controller = try! WorkspaceTestSupport.controller(in: dir, document: document)
        let presenter = WorkspaceNotificationPresenter()
        var published: [String] = []
        presenter.publish = { title, _, _ in published.append(title) }
        let runtime = WorkspaceSessionRuntime(
            documentController: controller,
            notificationPresenter: presenter,
            backendProvider: { nil },
            configProvider: { WorkspaceTestSupport.terminalConfig() },
        )

        runtime.mountSelectedWorkspace()
        runtime.mountSelectedWorkspace()

        XCTAssertNil(controller.workspace(id: "ws-1")?.mainSessionID)
        XCTAssertEqual(published, [L10n.Terminal.tmuxMissingTitle])
    }

    func testPrepareFailureNotifiesAndSkipsLaunch() {
        let dir = makeDir()
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        backend.prepareError = TmuxBackendError.commandFailed("boom")
        let controller = try! WorkspaceTestSupport.controller(in: dir, load: false)
        let presenter = WorkspaceNotificationPresenter()
        var published: [String] = []
        presenter.publish = { title, _, _ in published.append(title) }
        let runtime = makeRuntime(controller: controller, presenter: presenter, backend: backend)

        let session = runtime.startSession(
            id: "s1", cwd: dir.path, title: "Terminal", createdAt: Date(),
            backend: backend, tmuxExists: false,
        )

        XCTAssertNil(session)
        XCTAssertEqual(backend.calls, ["prepare:s1"])
        XCTAssertEqual(published, [L10n.Terminal.startFailed])
    }
}
