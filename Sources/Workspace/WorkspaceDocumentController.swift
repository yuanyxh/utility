import Foundation

@MainActor
final class WorkspaceDocumentController {
    private(set) var document = WorkspaceDocument()
    private(set) var didLoad = false
    private(set) var didRestore = false
    var isShuttingDown = false

    private let store: WorkspaceStore
    private let sessionStore: TerminalSessionStore
    private var storedByID: [String: StoredTerminalSession] = [:]

    init(
        store: WorkspaceStore = WorkspaceStore(),
        sessionStore: TerminalSessionStore = TerminalSessionStore(),
    ) {
        self.store = store
        self.sessionStore = sessionStore
    }

    var workspaces: [Workspace] { document.workspaces }

    var selectedWorkspace: Workspace? {
        document.workspaces.first { $0.id == document.selectedWorkspaceID }
    }

    func workspace(id: String) -> Workspace? {
        document.workspaces.first { $0.id == id }
    }

    func workspace(containingSession id: String) -> Workspace? {
        document.workspaces.first { $0.mainSessionID == id || $0.subSessionIDs.contains(id) }
    }

    func workspace(containingSubSession id: String) -> Workspace? {
        document.workspaces.first { $0.subSessionIDs.contains(id) }
    }

    func containsWorkspace(path: String) -> Bool {
        document.workspaces.contains { $0.path == path }
    }

    func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        store.backupSessionsIfNeeded()
        storedByID = Dictionary(
            uniqueKeysWithValues: sessionStore.load().map { ($0.id, $0) },
        )
        do {
            if let loaded = try store.load() {
                document = loaded
            } else {
                let stored = sessionStore.load()
                document = WorkspaceMigration.plan(sessions: stored)
                try? store.save(document)
                debugLog(
                    "[Workspace] migrated sessions=\(stored.count) workspaces=\(document.workspaces.count)",
                )
            }
            let reattributed = WorkspaceReattribution.apply(
                document: document, sessions: sessionStore.load(),
            )
            if reattributed != document {
                document = reattributed
                try? store.save(document)
            }
        } catch {
            debugLog("[Workspace] load failed: \(error)")
            document = WorkspaceMigration.plan(sessions: sessionStore.load())
            try? store.save(document)
        }
    }

    func markRestored() {
        didRestore = true
    }

    func persist(mountedSessions: [TerminalSession]) {
        loadIfNeeded()
        guard !isShuttingDown || !document.workspaces.isEmpty else { return }
        let current = Dictionary(uniqueKeysWithValues: mountedSessions.map { ($0.id, $0) })
        var entries: [StoredTerminalSession] = []
        for workspace in document.workspaces {
            if let main = workspace.mainSessionID {
                entries.append(entry(id: main, workspace: workspace, role: .main, current))
            }
            for sub in workspace.subSessionIDs {
                entries.append(entry(id: sub, workspace: workspace, role: .sub, current))
            }
        }
        // Restore has not run: keep stored ids so a failed launch does not prune sessions.
        if !didRestore {
            let ids = Set(entries.map(\.id))
            entries += sessionStore.load().filter { !ids.contains($0.id) }
        }
        sessionStore.save(entries)
        do {
            try store.save(document)
        } catch {
            debugLog("[Workspace] save failed: \(error)")
        }
    }

    func apply(restorePlan plan: WorkspaceRestorePlan) {
        for index in document.workspaces.indices {
            guard
                let workspacePlan = plan.workspaces.first(where: {
                    $0.workspaceID == document.workspaces[index].id
                })
            else { continue }
            if workspacePlan.rebuildMain {
                document.workspaces[index].mainSessionID = nil
            }
            document.workspaces[index].subSessionIDs = workspacePlan.subSessionIDs
            if let selected = document.workspaces[index].selectedSubSessionID,
                !workspacePlan.subSessionIDs.contains(selected)
            {
                document.workspaces[index].selectedSubSessionID =
                    workspacePlan.subSessionIDs.first
            }
        }
        didRestore = true
    }

    @discardableResult
    func createWorkspace(path: String) -> Workspace? {
        loadIfNeeded()
        let standardized = Workspace.standardizedPath(path)
        guard !containsWorkspace(path: standardized) else { return nil }
        let name = (standardized as NSString).lastPathComponent
        let workspace = Workspace(
            id: Workspace.identifier(forPath: standardized),
            name: name.isEmpty ? standardized : name,
            path: standardized,
        )
        document.workspaces.append(workspace)
        document.selectedWorkspaceID = workspace.id
        return workspace
    }

    @discardableResult
    func renameWorkspace(id: String, name: String) -> Bool {
        loadIfNeeded()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            let index = document.workspaces.firstIndex(where: { $0.id == id })
        else { return false }
        document.workspaces[index].name = trimmed
        return true
    }

    @discardableResult
    func removeWorkspace(id: String) -> Workspace? {
        loadIfNeeded()
        guard let workspace = document.workspaces.first(where: { $0.id == id }) else {
            return nil
        }
        document.workspaces.removeAll { $0.id == id }
        if document.selectedWorkspaceID == id {
            document.selectedWorkspaceID = document.workspaces.first?.id
        }
        return workspace
    }

    @discardableResult
    func selectWorkspace(id: String) -> Bool {
        loadIfNeeded()
        guard document.workspaces.contains(where: { $0.id == id }) else { return false }
        document.selectedWorkspaceID = id
        return true
    }

    func updateLayout(_ layout: WindowLayout) {
        loadIfNeeded()
        document.layout = layout.clamped()
    }

    @discardableResult
    func appendSubSession(id: String, to workspaceID: String) -> Bool {
        loadIfNeeded()
        guard let index = document.workspaces.firstIndex(where: { $0.id == workspaceID }) else {
            return false
        }
        document.workspaces[index].subSessionIDs.append(id)
        document.workspaces[index].selectedSubSessionID = id
        return true
    }

    @discardableResult
    func selectSubSession(id: String) -> Bool {
        loadIfNeeded()
        guard let workspaceID = document.selectedWorkspaceID,
            let index = document.workspaces.firstIndex(where: { $0.id == workspaceID }),
            document.workspaces[index].subSessionIDs.contains(id)
        else { return false }
        document.workspaces[index].selectedSubSessionID = id
        return true
    }

    @discardableResult
    func closeSubSession(id: String) -> Bool {
        loadIfNeeded()
        guard
            let index = document.workspaces.firstIndex(where: {
                $0.subSessionIDs.contains(id)
            })
        else { return false }
        document.workspaces[index].subSessionIDs.removeAll { $0 == id }
        if document.workspaces[index].selectedSubSessionID == id {
            document.workspaces[index].selectedSubSessionID =
                document.workspaces[index].subSessionIDs.first
        }
        return true
    }

    @discardableResult
    func setMainSessionID(_ sessionID: String?, for workspaceID: String) -> Bool {
        loadIfNeeded()
        guard let index = document.workspaces.firstIndex(where: { $0.id == workspaceID }) else {
            return false
        }
        document.workspaces[index].mainSessionID = sessionID
        return true
    }

    func sessionIDs(in workspace: Workspace) -> [String] {
        var ids = workspace.subSessionIDs
        if let main = workspace.mainSessionID { ids.append(main) }
        return ids
    }

    func cwd(for id: String, fallback: String) -> String {
        storedByID[id]?.cwd ?? fallback
    }

    func title(for id: String, fallback: String) -> String {
        storedByID[id]?.title ?? fallback
    }

    func createdAt(for id: String, fallback: Date) -> Date {
        storedByID[id]?.createdAt ?? fallback
    }

    func entry(
        id: String, workspace: Workspace, role: TerminalRole,
        _ current: [String: TerminalSession],
    ) -> StoredTerminalSession {
        if let stored = storedByID[id] {
            return StoredTerminalSession(
                id: id, title: stored.title, cwd: stored.cwd, backend: stored.backend,
                createdAt: stored.createdAt, workspaceID: workspace.id, role: role,
            )
        }
        let session = current[id]
        return StoredTerminalSession(
            id: id,
            title: session?.title ?? workspace.name,
            cwd: session?.cwd ?? workspace.path,
            backend: TmuxBackend.storageName,
            createdAt: session?.createdAt ?? workspace.createdAt,
            workspaceID: workspace.id,
            role: role,
        )
    }

    func updateStoredTitle(_ session: TerminalSession) {
        guard let stored = storedByID[session.id] else { return }
        storedByID[session.id] = StoredTerminalSession(
            id: stored.id, title: session.title, cwd: session.cwd,
            backend: stored.backend, createdAt: stored.createdAt,
            workspaceID: stored.workspaceID, role: stored.role,
        )
    }

    func removeReference(to sessionID: String) {
        for index in document.workspaces.indices {
            if document.workspaces[index].mainSessionID == sessionID {
                document.workspaces[index].mainSessionID = nil
            }
            document.workspaces[index].subSessionIDs.removeAll { $0 == sessionID }
            if document.workspaces[index].selectedSubSessionID == sessionID {
                document.workspaces[index].selectedSubSessionID =
                    document.workspaces[index].subSessionIDs.first
            }
        }
    }

    func loadDiskDocument() throws -> WorkspaceDocument? {
        try store.load()
    }

    func mergeProtocols(from disk: WorkspaceDocument) -> Bool {
        var changed = false
        for workspace in disk.workspaces {
            guard
                let index = document.workspaces.firstIndex(where: {
                    $0.id == workspace.id
                })
            else { continue }
            if document.workspaces[index].protocolConfig != workspace.protocolConfig {
                document.workspaces[index].protocolConfig = workspace.protocolConfig
                changed = true
            }
        }
        return changed
    }

    func reloadProtocols() -> Bool {
        guard didLoad, !isShuttingDown else { return false }
        let disk: WorkspaceDocument
        do {
            guard let loaded = try store.load() else { return false }
            disk = loaded
        } catch {
            debugLog("[Mesh] reload workspaces failed: \(error)")
            return false
        }
        return mergeProtocols(from: disk)
    }
}
