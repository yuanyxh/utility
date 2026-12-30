import Cocoa

@MainActor
protocol WorkspaceStateObserving: AnyObject {
    func workspaceStateDidChange(_ coordinator: WorkspaceCoordinator)
}

struct WorkspaceSessionSummary: Equatable {
    let id: String
    let title: String
    let cwd: String
    let role: TerminalRole
}

struct WorkspaceState {
    let document: WorkspaceDocument
    let sessions: [WorkspaceSessionSummary]
    let mainView: NSView?
    let subView: NSView?
    let onlineWorkspaceIDs: Set<String>

    init(
        document: WorkspaceDocument,
        sessions: [WorkspaceSessionSummary],
        mainView: NSView?,
        subView: NSView?,
        onlineWorkspaceIDs: Set<String> = [],
    ) {
        self.document = document
        self.sessions = sessions
        self.mainView = mainView
        self.subView = subView
        self.onlineWorkspaceIDs = onlineWorkspaceIDs
    }

    var workspaces: [Workspace] { document.workspaces }
    var selectedWorkspaceID: String? { document.selectedWorkspaceID }

    var selectedWorkspace: Workspace? {
        document.workspaces.first { $0.id == document.selectedWorkspaceID }
    }

    var mainSession: WorkspaceSessionSummary? {
        sessions.first { $0.role == .main }
    }

    var subSessions: [WorkspaceSessionSummary] {
        sessions.filter { $0.role == .sub }
    }
}
