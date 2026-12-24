import XCTest

@testable import utility

final class WorkspaceStateTests: XCTestCase {
    func testSelectedWorkspaceAndSessionSummaries() {
        let workspace = Workspace(id: "ws-1", name: "one", path: "/tmp/one")
        let document = WorkspaceDocument(
            selectedWorkspaceID: "ws-1", workspaces: [workspace])
        let main = WorkspaceSessionSummary(id: "m1", title: "main", cwd: "/tmp/one", role: .main)
        let sub = WorkspaceSessionSummary(id: "s1", title: "sub", cwd: "/tmp/sub", role: .sub)
        let state = WorkspaceState(
            document: document, sessions: [main, sub], mainView: nil, subView: nil)

        XCTAssertEqual(state.workspaces.map(\.id), ["ws-1"])
        XCTAssertEqual(state.selectedWorkspaceID, "ws-1")
        XCTAssertEqual(state.selectedWorkspace, workspace)
        XCTAssertEqual(state.mainSession, main)
        XCTAssertEqual(state.subSessions, [sub])
    }

    func testEmptyStateHasNoSelection() {
        let state = WorkspaceState(
            document: WorkspaceDocument(), sessions: [], mainView: nil, subView: nil)
        XCTAssertNil(state.selectedWorkspace)
        XCTAssertNil(state.mainSession)
        XCTAssertTrue(state.subSessions.isEmpty)
    }
}
