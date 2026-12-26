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
            fileURL: dir.appendingPathComponent("projects.json"),
            userID: "alice",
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
}
