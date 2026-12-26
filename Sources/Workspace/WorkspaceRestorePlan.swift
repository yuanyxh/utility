import Foundation

/// Live tmux sessions that can be re-attached, with dead main terminals marked for rebuild.
struct WorkspaceRestorePlan: Equatable {
    struct WorkspacePlan: Equatable {
        let workspaceID: String
        let mainSessionID: String?
        let subSessionIDs: [String]
        let rebuildMain: Bool
    }

    let workspaces: [WorkspacePlan]

    init(document: WorkspaceDocument, liveIDs: Set<String>) {
        workspaces = document.workspaces.map { workspace in
            let main = workspace.mainSessionID.flatMap { liveIDs.contains($0) ? $0 : nil }
            let subs = workspace.subSessionIDs.filter { liveIDs.contains($0) }
            return WorkspacePlan(
                workspaceID: workspace.id,
                mainSessionID: main,
                subSessionIDs: subs,
                rebuildMain: main == nil,
            )
        }
    }
}
