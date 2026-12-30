import XCTest

@testable import utility

@MainActor
private final class RecordingWorkspaceStateObserver: WorkspaceStateObserving {
    private(set) var changes = 0

    func workspaceStateDidChange(_: WorkspaceCoordinator) {
        changes += 1
    }
}

@MainActor
private final class BackendBox {
    var backend: TerminalBackendProtocol?
}

@MainActor
final class WorkspaceCoordinatorTests: XCTestCase {
    private func makeDir() -> URL {
        let dir = WorkspaceTestSupport.temporaryDirectory()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeCoordinator(
        dir: URL,
        backendBox: BackendBox,
        config: TerminalConfig,
        document: WorkspaceDocument? = nil,
    ) throws -> (WorkspaceCoordinator, WorkspaceDocumentController) {
        let controller = try WorkspaceTestSupport.controller(in: dir, document: document)
        let presenter = WorkspaceNotificationPresenter()
        let runtime = WorkspaceSessionRuntime(
            documentController: controller,
            notificationPresenter: presenter,
            backendProvider: { backendBox.backend },
            configProvider: { config },
        )
        let registry = WorkspaceProjectRegistry(
            fileURL: dir.appendingPathComponent("projects.json")
        )
        let coordinator = WorkspaceCoordinator(
            documentController: controller,
            notificationPresenter: presenter,
            sessionRuntime: runtime,
            windowRouter: WorkspaceWindowRouter(),
            configProvider: { config },
            workspaceConfigProvider: { WorkspaceConfig() },
            meshRuntime: FakeWorkspaceMeshRuntime(),
            startMeshTimers: false,
            subscribeEvents: false,
            projectRegistry: registry,
        )
        return (coordinator, controller)
    }

    private func registryEntries(in dir: URL) throws -> [String] {
        let data = try Data(contentsOf: dir.appendingPathComponent("projects.json"))
        let json = try JSONDecoder().decode(
            RegistryDocument.self, from: data)
        return json.projects.map(\.projectID)
    }

    private struct RegistryDocument: Decodable {
        let projects: [Entry]

        struct Entry: Decodable {
            let projectID: String

            enum CodingKeys: String, CodingKey {
                case projectID = "project_id"
            }
        }
    }

    func testRestoreRetriesWhenBackendIsUnavailable() throws {
        let dir = makeDir()
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig(restoreSessions: true)
        let (coordinator, controller) = try makeCoordinator(
            dir: dir, backendBox: box, config: config,
        )

        coordinator.restoreIfNeeded()
        XCTAssertFalse(controller.didRestore)

        box.backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        coordinator.restoreIfNeeded()
        XCTAssertTrue(controller.didRestore)
        coordinator.shutdown()
    }

    func testRestoreDisabledMarksRestoredAndNotifiesObserver() throws {
        let dir = makeDir()
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig(restoreSessions: false)
        let (coordinator, controller) = try makeCoordinator(
            dir: dir, backendBox: box, config: config,
        )
        let observer = RecordingWorkspaceStateObserver()
        coordinator.observer = observer

        coordinator.restoreIfNeeded()

        XCTAssertTrue(controller.didRestore)
        XCTAssertEqual(observer.changes, 1)
        coordinator.shutdown()
    }

    func testCreateAndRemoveWorkspaceSyncProjectRegistry() throws {
        let dir = makeDir()
        let project = dir.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config,
        )

        let workspace = try XCTUnwrap(coordinator.createWorkspace(path: project.path))
        XCTAssertEqual(try registryEntries(in: dir), [workspace.id])

        coordinator.removeWorkspace(id: workspace.id)
        XCTAssertEqual(try registryEntries(in: dir), [])
        coordinator.shutdown()
    }

    func testEnsureLoadedSyncsExistingWorkspaces() throws {
        let dir = makeDir()
        let project = dir.appendingPathComponent("existing")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-existing",
            workspaces: [
                Workspace(id: "ws-existing", name: "existing", path: project.path)
            ],
        )
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config, document: document,
        )

        _ = coordinator.state

        XCTAssertEqual(try registryEntries(in: dir), ["ws-existing"])
        coordinator.shutdown()
    }

    func testEnsureLoadedRetriesSyncAfterCorruptRegistryIsReplaced() throws {
        let dir = makeDir()
        let project = dir.appendingPathComponent("existing")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let registryURL = dir.appendingPathComponent("projects.json")
        try Data("{broken".utf8).write(to: registryURL)
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-existing",
            workspaces: [
                Workspace(id: "ws-existing", name: "existing", path: project.path)
            ],
        )
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config, document: document,
        )

        _ = coordinator.state
        XCTAssertEqual(try Data(contentsOf: registryURL), Data("{broken".utf8))

        try Data("{}".utf8).write(to: registryURL)
        _ = coordinator.state
        XCTAssertEqual(try registryEntries(in: dir), ["ws-existing"])
        coordinator.shutdown()
    }

    func testRemovingWorkspaceRestoresAliasWorkspaceRegistration() throws {
        let dir = makeDir()
        let project = dir.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: project)
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config,
        )

        let first = try XCTUnwrap(coordinator.createWorkspace(path: link.path))
        let second = try XCTUnwrap(coordinator.createWorkspace(path: project.path))
        XCTAssertEqual(try registryEntries(in: dir), [first.id])

        coordinator.removeWorkspace(id: first.id)
        XCTAssertEqual(try registryEntries(in: dir), [second.id])
        coordinator.shutdown()
    }

    func testCreateWorkspacesAddsMultipleAndSkipsDuplicates() throws {
        let dir = makeDir()
        let projectA = dir.appendingPathComponent("alpha")
        let projectB = dir.appendingPathComponent("beta")
        for project in [projectA, projectB] {
            try FileManager.default.createDirectory(
                at: project, withIntermediateDirectories: true,
            )
        }
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config,
        )

        let expectedIDs = [
            Workspace.identifier(forPath: projectA.path),
            Workspace.identifier(forPath: projectB.path),
        ]
        let observer = RecordingWorkspaceStateObserver()
        coordinator.observer = observer
        let created = coordinator.createWorkspaces(
            paths: [projectA.path, projectA.path, projectB.path],
        )
        XCTAssertEqual(created.map(\.id), expectedIDs)
        XCTAssertEqual(created.map(\.path), [projectA.path, projectB.path])
        XCTAssertEqual(coordinator.state.workspaces.map(\.id), expectedIDs)
        XCTAssertEqual(coordinator.state.selectedWorkspaceID, expectedIDs.last)
        XCTAssertEqual(try registryEntries(in: dir), expectedIDs)
        XCTAssertEqual(observer.changes, 1)
        coordinator.shutdown()
    }

    func testReorderWorkspacesPersistsOrderAndNotifiesObserver() throws {
        let dir = makeDir()
        let names = ["one", "two", "three"]
        var paths: [String] = []
        for name in names {
            let project = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: project, withIntermediateDirectories: true,
            )
            paths.append(project.path)
        }
        let workspaces = zip(names, paths).enumerated().map { index, item in
            Workspace(id: "ws-\(index)", name: item.0, path: item.1)
        }
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1", workspaces: workspaces,
        )
        let box = BackendBox()
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config, document: document,
        )
        let observer = RecordingWorkspaceStateObserver()
        coordinator.observer = observer
        _ = coordinator.state

        XCTAssertTrue(coordinator.reorderWorkspaces(ids: ["ws-2", "ws-0", "ws-1"]))
        XCTAssertEqual(coordinator.state.workspaces.map(\.id), ["ws-2", "ws-0", "ws-1"])
        XCTAssertEqual(observer.changes, 1)
        let saved = try WorkspaceTestSupport.store(in: dir).load()
        XCTAssertEqual(saved?.workspaces.map(\.id), ["ws-2", "ws-0", "ws-1"])

        XCTAssertFalse(coordinator.reorderWorkspaces(ids: ["ws-2", "ws-0", "ws-1"]))
        XCTAssertEqual(observer.changes, 1)
        coordinator.shutdown()
    }

    func testStateReportsOnlineOnlyForRunningAgentCommand() throws {
        let dir = makeDir()
        var workspaces: [Workspace] = []
        let entries: [(String?, String)] = [("m1", "ws-0"), ("m2", "ws-1"), (nil, "ws-2")]
        for (index, entry) in entries.enumerated() {
            let project = dir.appendingPathComponent("p\(index)")
            try FileManager.default.createDirectory(
                at: project, withIntermediateDirectories: true,
            )
            workspaces.append(
                Workspace(
                    id: entry.1, name: "w\(index)", path: project.path,
                    mainSessionID: entry.0,
                    protocolConfig: WorkspaceProtocolConfig(
                        startCommand: "/opt/homebrew/bin/claude",
                    ),
                ),
            )
        }
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-0", workspaces: workspaces,
        )
        let box = BackendBox()
        let backend = FakeWorkspaceTerminalBackend(logDirectory: dir)
        backend.live = ["m1", "m2"]
        backend.foreground = ["m1": "claude", "m2": "zsh"]
        box.backend = backend
        let config = WorkspaceTestSupport.terminalConfig()
        let (coordinator, _) = try makeCoordinator(
            dir: dir, backendBox: box, config: config, document: document,
        )

        XCTAssertEqual(coordinator.state.onlineWorkspaceIDs, ["ws-0"])
        backend.foreground["m2"] = "claude"
        XCTAssertEqual(coordinator.state.onlineWorkspaceIDs, ["ws-0", "ws-1"])
        backend.foreground.removeValue(forKey: "m1")
        backend.live.remove("m1")
        XCTAssertEqual(coordinator.state.onlineWorkspaceIDs, ["ws-1"])
        coordinator.shutdown()
    }
}
