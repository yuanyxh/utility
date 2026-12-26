import AppKit
import Foundation

/// Manages the supervised gateway roles: memory-worker, scheduler-worker and gateway-edge.
final class MCPProcessManager {
    static let shared = MCPProcessManager()

    enum State: String {
        case stopped, initializing, running, degraded, restarting, crashed
    }

    private(set) var state: State = .stopped {
        didSet {
            guard oldValue != state else { return }
            MCPMenuManager.shared.updateState(state)
            EventBus.shared.publish(AppEvent.mcpStateChanged, payload: state.rawValue)
        }
    }

    private var supervisor: GatewayProcessSupervisor?

    private var cachedServerPath: String?
    private var pythonChecked = false
    private var pythonAvailable = false

    private var mcpConfig: MCPConfig? {
        ConfigManager.shared.config.mcp
    }

    private var cachedPort: Int?
    private let portLock = NSLock()

    var currentPort: Int {
        let configured = mcpConfig?.port ?? 0
        if configured > 0 { return configured }

        portLock.lock()
        defer { portLock.unlock() }
        if let cachedPort { return cachedPort }
        if let recorded = PortProbe.recordedPort(service: PortProbe.Service.gatewayEdge) {
            cachedPort = recorded
            return recorded
        }
        let detected = PortProbe.detectAvailable(startingFrom: PortProbe.Base.gatewayEdge)
        cachedPort = detected
        return detected
    }

    private var maxRestarts: Int {
        mcpConfig?.maxRestarts ?? 3
    }

    private var restartDelaySec: Double {
        Double(mcpConfig?.restartDelayMs ?? 2000) / 1000.0
    }

    private var serverEnvironment: [String: String] {
        var overrides: [String: String] = [:]
        overrides[GatewayRuntimeContract.gatewayEdgePortEnv] = String(currentPort)
        overrides[GatewaySummarizeContract.memoryServerURLEnv] = HTTP.localBaseURL(port: currentPort)
        return PythonScriptRunner.environment(overrides: overrides)
    }

    var aggregateState: GatewayProcessSupervisor.AggregateState {
        supervisor?.aggregateState ?? .stopped
    }

    var roleStates: [GatewayRole: PythonDaemon.State] {
        supervisor?.roleStateSnapshot ?? [:]
    }

    private func resetPrefetch() {
        cachedServerPath = nil
        pythonChecked = false
        pythonAvailable = false
    }

    // MARK: - Public API

    func start(reuseIfHealthy: Bool = true) {
        guard mcpConfig?.enabled ?? false else {
            log("[MCP] Disabled by config, skipping")
            return
        }
        guard pythonCheck() else {
            state = .crashed
            return
        }
        let supervisor = ensureSupervisor()
        state = .initializing
        supervisor.start(reuseIfHealthy: reuseIfHealthy)
    }

    func forceRestart() {
        log("[MCP] Force restart (config reload)")
        resetPrefetch()
        guard let supervisor else {
            log("[MCP] No supervisor, cold start instead")
            start(reuseIfHealthy: false)
            return
        }
        supervisor.forceRestart()
    }

    func stop() {
        supervisor?.stop()
    }

    func stopAndWait() {
        supervisor?.stopAndWait()
    }

    func restart() {
        stop()
        start(reuseIfHealthy: false)
    }

    // MARK: - Pre-flight checks

    private func pythonCheck() -> Bool {
        if pythonChecked { return pythonAvailable }
        pythonChecked = true

        let venv = PythonScriptRunner.venvDir
        let venvPython = PythonScriptRunner.pythonVenvPath
        guard FileManager.default.fileExists(atPath: venvPython) else {
            let msg =
                EnvironmentProbe.resolvePython(atLeast: (3, 12)) == nil
                ? L10n.Notify.mcpEnvPythonMissing
                : L10n.Notify.mcpEnvVenvMissing
            log("[MCP] ❌ \(msg)")
            notify(L10n.Notify.mcpEnvCheckTitle, msg)
            pythonAvailable = false
            return false
        }
        if EnvironmentProbe.venvNeedsRebuild(at: venv) {
            let version = EnvironmentProbe.venvVersion(at: venv) ?? "unknown"
            let msg = L10n.Notify.mcpEnvVenvMissing
            log("[MCP] ❌ \(msg) (venv Python \(version) < 3.12)")
            notify(L10n.Notify.mcpEnvCheckTitle, msg)
            pythonAvailable = false
            return false
        }
        pythonAvailable = EnvironmentProbe.version(of: venvPython) != nil
        if !pythonAvailable {
            log("[MCP] ❌ Virtual environment Python unusable: \(venvPython)")
        }
        return pythonAvailable
    }

    // MARK: - Supervisor assembly

    private func ensureSupervisor() -> GatewayProcessSupervisor {
        if let supervisor { return supervisor }
        var configs: [GatewayRole: () -> PythonDaemon.Config] = [:]
        for role in GatewayRole.startupOrder {
            configs[role] = { [weak self] in
                self?.daemonConfig(for: role)
                    ?? PythonDaemon.Config.make(
                        entry: role.entry,
                        service: role.expectedService,
                        environment: { [:] },
                        logTag: role.rawValue
                    )
            }
        }
        let supervisor = GatewayProcessSupervisor(
            configuration: .init(configs: configs)
        )
        supervisor.onStateChange = { [weak self] aggregate in
            self?.applyAggregateState(aggregate)
        }
        supervisor.onRoleStateChange = { [weak self] role, roleState in
            self?.applyRoleState(role: role, state: roleState)
        }
        supervisor.onMaxRestarts = { [weak self] _ in
            self?.notifyCrash()
        }
        self.supervisor = supervisor
        return supervisor
    }

    private func daemonConfig(for role: GatewayRole) -> PythonDaemon.Config {
        switch role {
        case .memoryWorker, .schedulerWorker:
            return PythonDaemon.Config.make(
                entry: role.entry,
                socketPath: { role.socketPath },
                service: role.expectedService,
                readySignals: role.readySignals,
                maxRestarts: maxRestarts,
                restartDelaySec: restartDelaySec,
                stopTimeoutSec: role.stopTimeoutSeconds,
                environment: { PythonScriptRunner.environment(overrides: [:]) },
                logTag: role == .memoryWorker ? "MemoryWorker" : "SchedulerWorker"
            )
        case .gatewayEdge:
            return PythonDaemon.Config.make(
                entry: role.entry,
                port: { [weak self] in
                    self?.currentPort ?? PortProbe.Base.gatewayEdge
                },
                service: role.expectedService,
                readySignals: role.readySignals,
                maxRestarts: maxRestarts,
                restartDelaySec: restartDelaySec,
                stopTimeoutSec: role.stopTimeoutSeconds,
                environment: { [weak self] in
                    self?.serverEnvironment ?? [:]
                },
                logTag: "GatewayEdge"
            )
        }
    }

    private func applyAggregateState(_ aggregate: GatewayProcessSupervisor.AggregateState) {
        switch aggregate {
        case .stopped:
            state = .stopped
        case .initializing:
            state = .initializing
        case .running:
            state = .running
        case .degraded:
            state = .degraded
        case .restarting:
            state = .restarting
        case .crashed:
            state = .crashed
        }
    }

    private func applyRoleState(role: GatewayRole, state roleState: PythonDaemon.State) {
        guard role == .gatewayEdge else { return }
        switch roleState {
        case .running:
            if PortProbe.recordedPort(service: PortProbe.Service.gatewayEdge) != currentPort {
                PortProbe.recordState(
                    service: PortProbe.Service.gatewayEdge, port: currentPort)
            }
        case .crashed, .stopped:
            PortProbe.clearState(service: PortProbe.Service.gatewayEdge)
        case .starting, .restarting:
            break
        }
    }

    private func notify(_ title: String, _ body: String) {
        EventBus.shared.publish(AppEvent.notify, payload: NotificationPayload(title: title, body: body))
    }

    private func notifyCrash() {
        notify(L10n.Notify.mcpCrashedTitle, L10n.Notify.mcpCrashed(count: maxRestarts))
    }
}

// MARK: - Logger

private func log(_ msg: String) {
    debugLog(msg)
}
