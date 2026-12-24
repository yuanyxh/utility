import XCTest

@testable import utility

@MainActor
final class WorkspaceDocumentControllerTests: XCTestCase {
    private func makeDir() -> URL {
        let dir = WorkspaceTestSupport.temporaryDirectory()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testLoadIfNeededMigratesLegacySessions() throws {
        let dir = makeDir()
        let sessions = [
            StoredTerminalSession(
                id: "s1", title: "one", cwd: "/tmp/project-a", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 100),
            ),
            StoredTerminalSession(
                id: "s2", title: "two", cwd: "/tmp/project-a", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 200),
            ),
        ]
        let controller = try WorkspaceTestSupport.controller(in: dir, sessions: sessions)
        XCTAssertTrue(controller.didLoad)
        let workspace = try XCTUnwrap(controller.workspaces.first)
        XCTAssertEqual(controller.workspaces.count, 1)
        XCTAssertEqual(workspace.path, "/tmp/project-a")
        XCTAssertEqual(workspace.mainSessionID, "s1")
        XCTAssertEqual(workspace.subSessionIDs, ["s2"])
        XCTAssertEqual(try WorkspaceTestSupport.store(in: dir).load()?.workspaces.count, 1)
    }

    func testLoadReattributesLegacySessionIntoWorkspace() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(
                    id: "ws-1", name: "a", path: "/tmp/project-a", mainSessionID: "s0",
                    subSessionIDs: [],
                )
            ],
        )
        let sessions = [
            StoredTerminalSession(
                id: "s9", title: "legacy", cwd: "/tmp/project-a", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 300), workspaceID: "ws-1", role: .sub,
            )
        ]
        let controller = try WorkspaceTestSupport.controller(
            in: dir, document: document, sessions: sessions,
        )
        XCTAssertEqual(controller.workspaces.first?.subSessionIDs, ["s9"])
        XCTAssertEqual(controller.workspaces.first?.selectedSubSessionID, "s9")
        XCTAssertEqual(
            try WorkspaceTestSupport.store(in: dir).load()?.workspaces.first?.subSessionIDs,
            ["s9"],
        )
    }

    func testLoadQuarantinesCorruptDocumentAndMigrates() throws {
        let dir = makeDir()
        let fileURL = dir.appendingPathComponent("workspaces.json")
        try Data("not json".utf8).write(to: fileURL)
        let sessions = [
            StoredTerminalSession(
                id: "s1", title: "one", cwd: "/tmp/project-a", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 100),
            )
        ]
        let controller = try WorkspaceTestSupport.controller(in: dir, sessions: sessions)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files.filter { $0.hasPrefix("workspaces.json.corrupt-") }.count, 1)
        XCTAssertEqual(controller.workspaces.first?.path, "/tmp/project-a")
        XCTAssertEqual(try WorkspaceTestSupport.store(in: dir).load()?.workspaces.count, 1)
    }

    func testApplyRestorePlanRebuildsMainAndFiltersSubs() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(
                    id: "ws-1", name: "a", path: "/tmp/project-a", mainSessionID: "m1",
                    subSessionIDs: ["s1", "s2"], selectedSubSessionID: "s2",
                )
            ],
        )
        let controller = try WorkspaceTestSupport.controller(in: dir, document: document)
        let plan = WorkspaceRestorePlan(document: controller.document, liveIDs: ["s1"])
        controller.apply(restorePlan: plan)
        let workspace = try XCTUnwrap(controller.workspaces.first)
        XCTAssertTrue(controller.didRestore)
        XCTAssertNil(workspace.mainSessionID)
        XCTAssertEqual(workspace.subSessionIDs, ["s1"])
        XCTAssertEqual(workspace.selectedSubSessionID, "s1")
    }

    func testPersistKeepsStoredSessionsBeforeRestoreAndPrunesAfter() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(id: "ws-1", name: "a", path: "/tmp/project-a", mainSessionID: "s1")
            ],
        )
        let sessions = [
            StoredTerminalSession(
                id: "s1", title: "one", cwd: "/tmp/project-a", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 100),
            )
        ]
        let controller = try WorkspaceTestSupport.controller(
            in: dir, document: document, sessions: sessions,
        )
        controller.removeReference(to: "s1")
        controller.persist(mountedSessions: [])
        XCTAssertEqual(WorkspaceTestSupport.sessionStore(in: dir).load().map(\.id), ["s1"])

        controller.markRestored()
        controller.persist(mountedSessions: [])
        XCTAssertTrue(WorkspaceTestSupport.sessionStore(in: dir).load().isEmpty)
    }

    func testPersistWritesMountedSessionMetadata() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [Workspace(id: "ws-1", name: "a", path: "/tmp/project-a")],
        )
        let controller = try WorkspaceTestSupport.controller(in: dir, document: document)
        controller.setMainSessionID("new1", for: "ws-1")
        controller.markRestored()
        let mounted = TerminalSession(
            id: "new1", title: "New Title", cwd: "/tmp/new", shell: "/bin/zsh",
            fontSize: 12, createdAt: Date(timeIntervalSince1970: 500),
        )
        controller.persist(mountedSessions: [mounted])
        let saved = try XCTUnwrap(WorkspaceTestSupport.sessionStore(in: dir).load().first)
        XCTAssertEqual(saved.id, "new1")
        XCTAssertEqual(saved.title, "New Title")
        XCTAssertEqual(saved.cwd, "/tmp/new")
        XCTAssertEqual(saved.backend, "tmux")
        XCTAssertEqual(saved.workspaceID, "ws-1")
        XCTAssertEqual(saved.role, .main)
        XCTAssertEqual(saved.createdAt, Date(timeIntervalSince1970: 500))
    }

    func testWorkspaceCRUDAndSelection() throws {
        let dir = makeDir()
        let controller = try WorkspaceTestSupport.controller(in: dir)
        let first = try XCTUnwrap(controller.createWorkspace(path: "/tmp/one"))
        XCTAssertNil(controller.createWorkspace(path: "/tmp/one"))
        XCTAssertEqual(controller.document.selectedWorkspaceID, first.id)

        XCTAssertTrue(controller.renameWorkspace(id: first.id, name: "  renamed  "))
        XCTAssertEqual(controller.workspace(id: first.id)?.name, "renamed")
        XCTAssertFalse(controller.renameWorkspace(id: first.id, name: "   "))

        let second = try XCTUnwrap(controller.createWorkspace(path: "/tmp/two"))
        XCTAssertTrue(controller.selectWorkspace(id: second.id))
        controller.updateLayout(WindowLayout(sidebarWidth: 100, rightPaneWidth: 100))
        XCTAssertEqual(controller.document.layout.sidebarWidth, 180)
        XCTAssertEqual(controller.document.layout.rightPaneWidth, 320)

        XCTAssertTrue(controller.selectWorkspace(id: first.id))
        XCTAssertTrue(controller.appendSubSession(id: "sub1", to: first.id))
        XCTAssertEqual(controller.workspace(id: first.id)?.selectedSubSessionID, "sub1")
        XCTAssertTrue(controller.selectSubSession(id: "sub1"))
        XCTAssertTrue(controller.closeSubSession(id: "sub1"))
        XCTAssertNil(controller.workspace(id: first.id)?.selectedSubSessionID)
        XCTAssertNil(controller.workspace(containingSubSession: "sub1"))

        XCTAssertNotNil(controller.removeWorkspace(id: first.id))
        XCTAssertEqual(controller.document.selectedWorkspaceID, second.id)
        XCTAssertNil(controller.workspace(id: first.id))
    }

    func testStoredSessionMetadataLookupAndTitleUpdate() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1",
            workspaces: [
                Workspace(id: "ws-1", name: "a", path: "/tmp/project-a", mainSessionID: "s1")
            ],
        )
        let sessions = [
            StoredTerminalSession(
                id: "s1", title: "Saved", cwd: "/tmp/saved", backend: "tmux",
                createdAt: Date(timeIntervalSince1970: 100),
            )
        ]
        let controller = try WorkspaceTestSupport.controller(
            in: dir, document: document, sessions: sessions,
        )
        XCTAssertEqual(controller.title(for: "s1", fallback: "fallback"), "Saved")
        XCTAssertEqual(controller.cwd(for: "s1", fallback: "/fallback"), "/tmp/saved")
        XCTAssertEqual(
            controller.createdAt(for: "s1", fallback: Date(timeIntervalSince1970: 0)),
            Date(timeIntervalSince1970: 100),
        )

        let session = TerminalSession(
            id: "s1", title: "Updated", cwd: "/tmp/updated", shell: "/bin/zsh", fontSize: 12,
        )
        controller.updateStoredTitle(session)
        XCTAssertEqual(controller.title(for: "s1", fallback: "fallback"), "Updated")
        XCTAssertEqual(controller.cwd(for: "s1", fallback: "/fallback"), "/tmp/updated")
    }

    func testReloadProtocolsMergesDiskChanges() throws {
        let dir = makeDir()
        let document = WorkspaceDocument(
            workspaces: [
                Workspace(id: "ws-1", name: "a", path: "/tmp/a"),
                Workspace(id: "ws-2", name: "b", path: "/tmp/b"),
            ]
        )
        let controller = try WorkspaceTestSupport.controller(in: dir, document: document)
        try WorkspaceTestSupport.store(in: dir).updateProtocol(
            matching: { $0.id == "ws-1" },
            mutate: { $0.startCommand = "codex" },
        )
        XCTAssertTrue(controller.reloadProtocols())
        XCTAssertEqual(
            controller.workspace(id: "ws-1")?.protocolConfig?.startCommand, "codex",
        )
        XCTAssertNil(controller.workspace(id: "ws-2")?.protocolConfig)
        XCTAssertFalse(controller.reloadProtocols())
    }
}
