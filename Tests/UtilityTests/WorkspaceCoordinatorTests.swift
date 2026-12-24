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
    ) throws -> (WorkspaceCoordinator, WorkspaceDocumentController) {
        let controller = try WorkspaceTestSupport.controller(in: dir)
        let presenter = WorkspaceNotificationPresenter()
        let runtime = WorkspaceSessionRuntime(
            documentController: controller,
            notificationPresenter: presenter,
            backendProvider: { backendBox.backend },
            configProvider: { config },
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
        )
        return (coordinator, controller)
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
}
