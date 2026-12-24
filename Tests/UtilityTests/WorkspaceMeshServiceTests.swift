import XCTest

@testable import utility

private final class RecordingMeshClient: MeshClientProtocol, @unchecked Sendable {
    private(set) var registered: [MeshCard] = []
    private(set) var deregistered: [String] = []
    let inboxRoot: String

    init(inboxRoot: String = "/tmp/mesh-inbox-test") {
        self.inboxRoot = inboxRoot
    }

    func register(_ card: MeshCard) async throws -> MeshCard {
        registered.append(card)
        var stored = card
        stored.endpoint = "\(inboxRoot)/\(card.id)"
        return stored
    }

    func touch(serviceID _: String, status _: String?) async throws {}

    func deregister(serviceID: String) async throws {
        deregistered.append(serviceID)
    }

    func list() async throws -> [MeshCard] { [] }
}

@MainActor
final class WorkspaceMeshServiceTests: XCTestCase {
    private func makeDir() -> URL {
        let dir = WorkspaceTestSupport.temporaryDirectory()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeController(
        in dir: URL, protocolConfig: WorkspaceProtocolConfig? = nil,
    ) throws -> WorkspaceDocumentController {
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(
                    id: "ws-1", name: "proj", path: dir.path, mainSessionID: "m1",
                    protocolConfig: protocolConfig,
                )
            ],
        )
        return try WorkspaceTestSupport.controller(in: dir, document: document)
    }

    private func makeService(
        controller: WorkspaceDocumentController,
        runtime: FakeWorkspaceMeshRuntime,
        client: RecordingMeshClient,
        interval: TimeInterval = 60,
    ) -> WorkspaceMeshService {
        let mesh = WorkspaceMeshCoordinator { _ in client }
        return WorkspaceMeshService(
            documentController: controller,
            runtime: runtime,
            mesh: mesh,
            inboxWatcher: WorkspaceInboxWatcher(),
            meshRetryInterval: interval,
            startTimers: false,
        )
    }

    func testRefreshMeshRegistersAndRemovalDeregisters() async throws {
        let dir = makeDir()
        let controller = try makeController(in: dir)
        let runtime = FakeWorkspaceMeshRuntime()
        runtime.snapshot = WorkspaceMeshSessionSnapshot(
            live: ["m1"], foreground: ["m1": "claude"],
        )
        runtime.effectiveCommand = "claude"
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let service = makeService(controller: controller, runtime: runtime, client: client)
        service.isEnabledProvider = { true }
        service.portProvider = { 9001 }
        addTeardownBlock { @MainActor in service.stop() }

        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(client.registered.map(\.id), ["ws-1"])
        XCTAssertEqual(client.registered.first?.status, "ready")
        XCTAssertEqual(client.registered.first?.startCommand, "claude")
        XCTAssertNotNil(service.inboxDirectories["ws-1"])

        controller.removeWorkspace(id: "ws-1")
        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(client.deregistered, ["ws-1"])
        service.stop()
    }

    func testRefreshMeshSkipsDisabledProtocol() async throws {
        let dir = makeDir()
        let controller = try makeController(
            in: dir, protocolConfig: WorkspaceProtocolConfig(enabled: false),
        )
        let runtime = FakeWorkspaceMeshRuntime()
        runtime.effectiveCommand = "claude"
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let service = makeService(controller: controller, runtime: runtime, client: client)
        service.isEnabledProvider = { true }
        service.portProvider = { 9001 }
        addTeardownBlock { @MainActor in service.stop() }

        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(client.registered.isEmpty)
        service.stop()
    }

    func testDisabledGateClearsInboxAndStopsMesh() async throws {
        let dir = makeDir()
        let controller = try makeController(in: dir)
        let runtime = FakeWorkspaceMeshRuntime()
        runtime.snapshot = WorkspaceMeshSessionSnapshot(
            live: ["m1"], foreground: ["m1": "claude"],
        )
        runtime.effectiveCommand = "claude"
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let service = makeService(controller: controller, runtime: runtime, client: client)
        var enabled = true
        service.isEnabledProvider = { enabled }
        service.portProvider = { 9001 }
        addTeardownBlock { @MainActor in service.stop() }

        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(service.inboxDirectories.isEmpty)

        enabled = false
        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(service.inboxDirectories.isEmpty)
        XCTAssertEqual(service.meshRetryAttempts, 0)
        XCTAssertEqual(client.deregistered, ["ws-1"])
        service.stop()
    }

    func testMCPStateStoppedClearsInboxAndStopsMesh() async throws {
        let dir = makeDir()
        let controller = try makeController(in: dir)
        let runtime = FakeWorkspaceMeshRuntime()
        runtime.snapshot = WorkspaceMeshSessionSnapshot(
            live: ["m1"], foreground: ["m1": "claude"],
        )
        runtime.effectiveCommand = "claude"
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let service = makeService(controller: controller, runtime: runtime, client: client)
        service.isEnabledProvider = { true }
        service.portProvider = { 9001 }
        addTeardownBlock { @MainActor in service.stop() }

        service.refreshMesh()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNotNil(service.inboxDirectories["ws-1"])

        service.handleMCPStateChanged(.stopped)
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(service.inboxDirectories.isEmpty)
        XCTAssertEqual(client.deregistered, ["ws-1"])
        service.stop()
    }

    func testReloadProtocolsRefreshesAndNotifiesState() throws {
        let dir = makeDir()
        let controller = try makeController(in: dir)
        let runtime = FakeWorkspaceMeshRuntime()
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let service = makeService(controller: controller, runtime: runtime, client: client)
        service.isEnabledProvider = { false }
        addTeardownBlock { @MainActor in service.stop() }
        var stateChanges = 0
        service.onStateChanged = { stateChanges += 1 }

        try WorkspaceTestSupport.store(in: dir).updateProtocol(
            matching: { $0.id == "ws-1" },
            mutate: { $0.startCommand = "codex" },
        )
        service.reloadProtocolsFromDisk()
        XCTAssertEqual(
            controller.workspace(id: "ws-1")?.protocolConfig?.startCommand, "codex",
        )
        XCTAssertEqual(stateChanges, 1)

        service.reloadProtocolsFromDisk()
        XCTAssertEqual(stateChanges, 1)
        service.stop()
    }
}

@MainActor
final class WorkspaceMeshTests: XCTestCase {
    func testMeshRetryLimitIsThirty() {
        XCTAssertEqual(WorkspaceMeshService.meshRetryLimit, 30)
    }

    func testRetryAttemptsStopAtLimitAndReset() throws {
        let dir = WorkspaceTestSupport.temporaryDirectory()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let controller = try WorkspaceTestSupport.controller(in: dir)
        let runtime = FakeWorkspaceMeshRuntime()
        let client = RecordingMeshClient(inboxRoot: dir.path)
        let mesh = WorkspaceMeshCoordinator { _ in client }
        let service = WorkspaceMeshService(
            documentController: controller,
            runtime: runtime,
            mesh: mesh,
            inboxWatcher: WorkspaceInboxWatcher(),
            meshRetryInterval: 60,
            startTimers: false,
        )
        service.isEnabledProvider = { true }
        service.portProvider = { 0 }
        addTeardownBlock { @MainActor in service.stop() }

        for _ in 0..<30 {
            service.refreshMesh()
        }
        XCTAssertEqual(service.meshRetryAttempts, 30)

        service.refreshMesh()
        XCTAssertEqual(service.meshRetryAttempts, 0)
        service.stop()
    }
}
