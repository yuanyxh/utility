import XCTest

@testable import utility

final class WorkspaceProtocolTests: XCTestCase {
    func testLegacyDocumentLoadsWithoutProtocol() throws {
        let json = """
            {"version":2,"workspaces":[{"id":"ws-1","name":"a","path":"/tmp","subSessionIDs":[]}]}
            """
        let document = try WorkspaceJSON.decode(Data(json.utf8))
        XCTAssertEqual(document.workspaces.count, 1)
        XCTAssertNil(document.workspaces[0].protocolConfig)
    }

    func testNormalizedKeepsProtocol() {
        let workspace = Workspace(
            id: "ws-1",
            name: "a",
            path: "/tmp",
            protocolConfig: WorkspaceProtocolConfig(startCommand: "claude"),
        )
        let document = WorkspaceDocument(workspaces: [workspace]).normalized()
        XCTAssertEqual(document.workspaces.first?.protocolConfig?.startCommand, "claude")
    }

    func testEncodeOmitsNilProtocol() throws {
        let document = WorkspaceDocument(workspaces: [Workspace(id: "ws-1", name: "a", path: "/tmp")])
        let data = try WorkspaceJSON.encode(document)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"protocol\""))
    }

    func testEncodeWritesProtocol() throws {
        let workspace = Workspace(
            id: "ws-1",
            name: "a",
            path: "/tmp",
            protocolConfig: WorkspaceProtocolConfig(serviceName: "utility"),
        )
        let data = try WorkspaceJSON.encode(WorkspaceDocument(workspaces: [workspace]))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"protocol\""))
        XCTAssertTrue(text.contains("utility"))
    }

    func testMeshGateMatrix() {
        XCTAssertTrue(
            MeshGate.isEnabled(
                mcpEnabled: true, gatewayAvailable: true, gatewayRunning: true))
        XCTAssertFalse(
            MeshGate.isEnabled(
                mcpEnabled: false, gatewayAvailable: true, gatewayRunning: true))
        XCTAssertFalse(
            MeshGate.isEnabled(
                mcpEnabled: true, gatewayAvailable: false, gatewayRunning: true))
        XCTAssertFalse(
            MeshGate.isEnabled(
                mcpEnabled: true, gatewayAvailable: true, gatewayRunning: false))
    }

    func testResolvedStartCommandPrefersOwn() {
        let resolved = WorkspaceProtocolConfig.resolvedStartCommand(
            own: "claude --continue", fallback: "claude")
        XCTAssertEqual(resolved, "claude --continue")
    }

    func testResolvedStartCommandFallsBack() {
        let resolved = WorkspaceProtocolConfig.resolvedStartCommand(
            own: "  ", fallback: " claude ")
        XCTAssertEqual(resolved, "claude")
    }

    func testResolvedStartCommandEmptyMeansNil() {
        XCTAssertNil(WorkspaceProtocolConfig.resolvedStartCommand(own: nil, fallback: ""))
        XCTAssertNil(WorkspaceProtocolConfig.resolvedStartCommand(own: "", fallback: nil))
    }

    func testWorkspaceConfigDecodesAgentCli() throws {
        let config = try JSONDecoder().decode(
            WorkspaceConfig.self, from: Data(#"{"agentCli":"claude --continue"}"#.utf8))
        XCTAssertEqual(config.agentCli, "claude --continue")
        let empty = try JSONDecoder().decode(WorkspaceConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.agentCli, "")
    }

    func testProtocolEnabledDefaultsTrue() throws {
        let json = #"{"startCommand":"claude"}"#
        let config = try JSONDecoder().decode(
            WorkspaceProtocolConfig.self, from: Data(json.utf8))
        XCTAssertTrue(config.enabled)
        let disabled = try JSONDecoder().decode(
            WorkspaceProtocolConfig.self, from: Data(#"{"enabled":false}"#.utf8))
        XCTAssertFalse(disabled.enabled)
    }

    private func makeStore() -> (WorkspaceStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-store-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return (WorkspaceStore(fileURL: dir.appendingPathComponent("workspaces.json")), dir)
    }

    func testAppSaveKeepsProtocolWrittenByCLI() throws {
        let (store, _) = makeStore()
        let initial = WorkspaceDocument(workspaces: [
            Workspace(id: "ws-1", name: "a", path: "/tmp/a")
        ])
        try store.save(initial)
        try store.updateProtocol(
            matching: { $0.id == "ws-1" },
            mutate: { config in
                config.enabled = false
                config.startCommand = "claude"
            },
        )
        var appDocument = initial
        appDocument.selectedWorkspaceID = "ws-1"
        try store.save(appDocument)
        let loaded = try store.load()
        XCTAssertEqual(loaded?.selectedWorkspaceID, "ws-1")
        XCTAssertEqual(loaded?.workspaces.first?.protocolConfig?.enabled, false)
        XCTAssertEqual(loaded?.workspaces.first?.protocolConfig?.startCommand, "claude")
    }

    func testCLIUpdateKeepsAppFields() throws {
        let (store, _) = makeStore()
        try store.save(
            WorkspaceDocument(
                selectedWorkspaceID: "ws-1",
                layout: WindowLayout(sidebarWidth: 300, rightPaneWidth: 640),
                workspaces: [
                    Workspace(
                        id: "ws-1", name: "a", path: "/tmp/a",
                        mainSessionID: "s-1", subSessionIDs: ["s-2"])
                ],
            ))
        let updated = try store.updateProtocol(
            matching: { $0.path == "/tmp/a" },
            mutate: { $0.startCommand = "codex" },
        )
        XCTAssertEqual(updated.protocolConfig?.startCommand, "codex")
        let loaded = try store.load()
        XCTAssertEqual(loaded?.layout.sidebarWidth, 300)
        XCTAssertEqual(loaded?.workspaces.first?.mainSessionID, "s-1")
        XCTAssertEqual(loaded?.workspaces.first?.subSessionIDs, ["s-2"])
    }

    func testCLIUpdateMissingWorkspaceThrows() throws {
        let (store, _) = makeStore()
        try store.save(
            WorkspaceDocument(workspaces: [
                Workspace(id: "ws-1", name: "a", path: "/tmp/a")
            ]))
        XCTAssertThrowsError(
            try store.updateProtocol(
                matching: { $0.id == "missing" },
                mutate: { $0.enabled = false },
            )
        )
    }

    func testSaveQuarantinesCorruptDiskInsteadOfOverwriting() throws {
        let (store, dir) = makeStore()
        let fileURL = dir.appendingPathComponent("workspaces.json")
        try Data("not json".utf8).write(to: fileURL)
        XCTAssertThrowsError(
            try store.save(
                WorkspaceDocument(workspaces: [
                    Workspace(id: "ws-1", name: "a", path: "/tmp/a")
                ]))
        )
        let quarantined = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("workspaces.json.corrupt-") }
        XCTAssertEqual(quarantined.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testConcurrentAppAndCLIWritesKeepBothFieldSets() throws {
        let (store, dir) = makeStore()
        let fileURL = dir.appendingPathComponent("workspaces.json")
        try store.save(
            WorkspaceDocument(workspaces: [
                Workspace(id: "ws-1", name: "a", path: "/tmp/a")
            ]))
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "workspace-store-test", attributes: .concurrent)
        for _ in 0..<20 {
            group.enter()
            queue.async {
                defer { group.leave() }
                let appStore = WorkspaceStore(
                    fileURL: fileURL,
                    sessionsURL: dir.appendingPathComponent("terminal-sessions.json"),
                )
                try? appStore.save(
                    WorkspaceDocument(
                        selectedWorkspaceID: "ws-1",
                        workspaces: [
                            Workspace(id: "ws-1", name: "renamed", path: "/tmp/a")
                        ],
                    ))
            }
            group.enter()
            queue.async {
                defer { group.leave() }
                let cliStore = WorkspaceStore(
                    fileURL: fileURL,
                    sessionsURL: dir.appendingPathComponent("terminal-sessions.json"),
                )
                try? cliStore.updateProtocol(
                    matching: { $0.id == "ws-1" },
                    mutate: { $0.startCommand = "codex" },
                )
            }
        }
        group.wait()
        let loaded = try WorkspaceStore(
            fileURL: fileURL,
            sessionsURL: dir.appendingPathComponent("terminal-sessions.json"),
        ).load()
        XCTAssertEqual(loaded?.selectedWorkspaceID, "ws-1")
        XCTAssertEqual(loaded?.workspaces.first?.name, "renamed")
        XCTAssertEqual(loaded?.workspaces.first?.protocolConfig?.startCommand, "codex")
    }
}
