import Foundation

struct WorkspaceMeshSessionSnapshot: Equatable {
    let live: Set<String>
    let foreground: [String: String]
}

@MainActor
protocol WorkspaceMeshRuntime: AnyObject {
    var workspaces: [Workspace] { get }
    func sessionSnapshot() -> WorkspaceMeshSessionSnapshot
    func effectiveStartCommand(for workspace: Workspace) -> String?
    func environment(for workspace: Workspace) -> [String: String]
    @discardableResult func sendCommand(_ command: String, to sessionID: String) -> Bool
    @discardableResult
    func startWorkspaceMainSession(serviceID: String, initialCommand: String) -> Bool
    func protocolChanged()
    func notify(title: String, body: String)
    func stateChanged()
}

@MainActor
final class WorkspaceMeshCommandRouter {
    private let runtime: WorkspaceMeshRuntime
    private let agentCheckIntervalNanoseconds: UInt64
    private let agentCheckLimit: Int
    private let taskCleanupNanoseconds: UInt64
    private let taskSendGapNanoseconds: UInt64

    private var agentChecks: [String: Int] = [:]
    private var startingServices: Set<String> = []
    private var pendingTasks: [String: MeshTaskQueue] = [:]
    private var taskTokens: [String: UUID] = [:]

    init(
        runtime: WorkspaceMeshRuntime,
        agentCheckIntervalNanoseconds: UInt64 = 1_000_000_000,
        agentCheckLimit: Int = 15,
        taskCleanupNanoseconds: UInt64 = 15_000_000_000,
        taskSendGapNanoseconds: UInt64 = 1_000_000_000,
    ) {
        self.runtime = runtime
        self.agentCheckIntervalNanoseconds = agentCheckIntervalNanoseconds
        self.agentCheckLimit = agentCheckLimit
        self.taskCleanupNanoseconds = taskCleanupNanoseconds
        self.taskSendGapNanoseconds = taskSendGapNanoseconds
    }

    func handleMeshMessage(serviceID: String, text: String) {
        guard let data = text.data(using: .utf8),
            let json = try? ConfigValue.loadJSON(data),
            json.objectValue != nil
        else { return }
        let payload = json["payload"] ?? .object([:])
        let kind =
            json["kind"]?.stringValue
            ?? ProtocolConventions.DomainStatus.MeshMessageKind.notify
        if kind == ProtocolConventions.DomainStatus.MeshMessageKind.control,
            payload["action"]?.stringValue == "start"
        {
            debugLog("[Mesh] start request for \(serviceID)")
            startRequested(serviceID: serviceID)
            return
        }
        let sender = json["sender"]?.stringValue ?? serviceID
        let body = payload["text"]?.stringValue ?? ""
        if kind == ProtocolConventions.DomainStatus.MeshMessageKind.task
            || kind == ProtocolConventions.DomainStatus.MeshMessageKind.reply
        {
            let messageID = json["id"]?.stringValue ?? ""
            guard !messageID.isEmpty,
                !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                debugLog("[Mesh] \(kind) ignored: invalid message")
                return
            }
            debugLog("[Mesh] \(kind) from \(sender) id=\(messageID)")
            deliverMeshPrompt(
                serviceID: serviceID, sender: sender, messageID: messageID, text: body,
                expectsReply: kind == ProtocolConventions.DomainStatus.MeshMessageKind.task)
            return
        }
        debugLog("[Mesh] message from \(sender)")
        runtime.notify(title: sender, body: body.isEmpty ? text : body)
    }

    private func deliverMeshPrompt(
        serviceID: String, sender: String, messageID: String, text: String, expectsReply: Bool
    ) {
        guard let workspace = runtime.workspaces.first(where: { $0.id == serviceID }) else {
            return
        }
        let prompt = MeshTaskPrompt.render(
            id: messageID, sender: sender, serviceID: workspace.id, text: text,
            expectsReply: expectsReply)
        let sessions = runtime.sessionSnapshot()
        let ready = isAgentRunning(workspace, sessions: sessions)
        if ready, let mainID = workspace.mainSessionID,
            runtime.sendCommand(prompt, to: mainID)
        {
            return
        }
        enqueueTask(serviceID: serviceID, prompt: prompt)
        if ready {
            scheduleAgentCheck(serviceID: serviceID)
        } else {
            startRequested(serviceID: serviceID)
        }
    }

    private func isAgentRunning(
        _ workspace: Workspace, sessions: WorkspaceMeshSessionSnapshot,
    ) -> Bool {
        MeshAgentState.isRunning(
            startCommand: runtime.effectiveStartCommand(for: workspace),
            mainSessionID: workspace.mainSessionID,
            live: sessions.live,
            foreground: sessions.foreground,
        )
    }

    private func scheduleAgentCheck(serviceID: String) {
        let attempts = agentChecks[serviceID, default: 0]
        guard attempts < agentCheckLimit else {
            finishAgentCheck(serviceID: serviceID)
            return
        }
        agentChecks[serviceID] = attempts + 1
        let interval = agentCheckIntervalNanoseconds
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: interval)
            guard let self else { return }
            let sessions = runtime.sessionSnapshot()
            guard
                let workspace = runtime.workspaces.first(where: { $0.id == serviceID }),
                !isAgentRunning(workspace, sessions: sessions)
            else {
                finishAgentCheck(serviceID: serviceID)
                return
            }
            runtime.protocolChanged()
            scheduleAgentCheck(serviceID: serviceID)
        }
    }

    private func finishAgentCheck(serviceID: String) {
        agentChecks[serviceID] = nil
        startingServices.remove(serviceID)
        if let workspace = runtime.workspaces.first(where: { $0.id == serviceID }),
            isAgentRunning(workspace, sessions: runtime.sessionSnapshot())
        {
            flushPendingTasks(serviceID: serviceID)
        }
        runtime.protocolChanged()
    }

    private func enqueueTask(serviceID: String, prompt: String) {
        var queue = pendingTasks[serviceID, default: MeshTaskQueue()]
        let startsWindow = queue.isEmpty
        if queue.push(prompt) {
            debugLog("[Mesh] task queue full id=\(serviceID)")
        }
        pendingTasks[serviceID] = queue
        if startsWindow {
            scheduleTaskCleanup(serviceID: serviceID)
        }
    }

    private func flushPendingTasks(serviceID: String) {
        guard let queue = pendingTasks.removeValue(forKey: serviceID) else { return }
        taskTokens[serviceID] = nil
        guard !queue.prompts.isEmpty else { return }
        let gap = taskSendGapNanoseconds
        Task { @MainActor [weak self] in
            for (index, prompt) in queue.prompts.enumerated() {
                if index > 0 {
                    try? await Task.sleep(nanoseconds: gap)
                }
                guard let self else { return }
                if !sendPendingPrompt(serviceID: serviceID, prompt: prompt) {
                    enqueueTask(serviceID: serviceID, prompt: prompt)
                }
            }
        }
    }

    private func sendPendingPrompt(serviceID: String, prompt: String) -> Bool {
        guard let workspace = runtime.workspaces.first(where: { $0.id == serviceID }),
            let mainID = workspace.mainSessionID,
            isAgentRunning(workspace, sessions: runtime.sessionSnapshot())
        else { return false }
        return runtime.sendCommand(prompt, to: mainID)
    }

    private func scheduleTaskCleanup(serviceID: String) {
        let token = UUID()
        taskTokens[serviceID] = token
        let delay = taskCleanupNanoseconds
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self, taskTokens[serviceID] == token,
                pendingTasks[serviceID]?.isEmpty == false
            else { return }
            pendingTasks[serviceID] = nil
            taskTokens[serviceID] = nil
            debugLog("[Mesh] task queue expired id=\(serviceID)")
        }
    }

    private func startRequested(serviceID: String) {
        guard !startingServices.contains(serviceID) else { return }
        guard let workspace = runtime.workspaces.first(where: { $0.id == serviceID }),
            let command = runtime.effectiveStartCommand(for: workspace)
        else {
            runtime.protocolChanged()
            return
        }
        let sessions = runtime.sessionSnapshot()
        if isAgentRunning(workspace, sessions: sessions) {
            flushPendingTasks(serviceID: serviceID)
            return
        }
        startingServices.insert(serviceID)
        defer { runtime.protocolChanged() }
        if let mainID = workspace.mainSessionID, sessions.live.contains(mainID) {
            guard MeshAgentState.isShell(sessions.foreground[mainID]) else {
                debugLog("[Mesh] start blocked: pane busy id=\(mainID)")
                startingServices.remove(serviceID)
                return
            }
            guard runtime.sendCommand(agentLaunchCommand(for: workspace, base: command), to: mainID)
            else {
                debugLog("[Mesh] start failed: send-keys id=\(mainID)")
                startingServices.remove(serviceID)
                return
            }
            scheduleAgentCheck(serviceID: serviceID)
            return
        }
        guard runtime.startWorkspaceMainSession(serviceID: serviceID, initialCommand: command)
        else {
            startingServices.remove(serviceID)
            return
        }
        runtime.stateChanged()
        scheduleAgentCheck(serviceID: serviceID)
    }

    private func agentLaunchCommand(for workspace: Workspace, base: String) -> String {
        let env = runtime.environment(for: workspace)
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(TerminalShell.quote($0.value))" }
            .joined(separator: " ")
        let body = env.isEmpty ? base : "\(env) \(base)"
        return "(cd \(TerminalShell.quote(workspace.path)) && \(body))"
    }
}
