import AppKit
import Foundation

/// Manages the Python MCP server subprocess lifecycle.
/// Starts on app launch, restarts on crash (maxRestarts), stops on app quit.
/// All config is read live from ConfigManager; stale values are never cached.
/// Process lifecycle (start / crash restart / health check / stop) is delegated
/// to PythonDaemon; this class owns the business decisions: State semantics,
/// event broadcast, reuse probing, crash notification, and the Python pre-flight check.
final class MCPProcessManager {
    static let shared = MCPProcessManager()

    enum State: String {
        case stopped, initializing, running, restarting, crashed
    }

    private(set) var state: State = .stopped {
        didSet {
            guard oldValue != state else { return }
            MCPMenuManager.shared.updateState(state)
            // Broadcast for menu bar integration (P4)
            EventBus.shared.publish(AppEvent.mcpStateChanged, payload: state.rawValue)
        }
    }

    private var daemon: PythonDaemon?

    // Pre-flight cache (config is not cached, but the Python check result is —
    // the Python version does not change at runtime)
    private var cachedServerPath: String?
    private var pythonChecked = false
    private var pythonAvailable = false

    /// Config read (live, not cached)
    private var mcpConfig: MCPConfig? {
        ConfigManager.shared.config.mcp
    }

    /// Auto-detected port (used only when the `port` config is 0).
    ///
    /// **Must be cached**: probing works by a bind test, and once the MCP service
    /// is up it holds this port itself — probing again would skip it and return
    /// the next one (9001 → 9002). This used to be a computed property that
    /// re-probed on every access, so any runtime read returned a drifting value.
    private var cachedPort: Int?
    private let portLock = NSLock()

    /// The port actually used by this run. Both the server side (the daemon's
    /// launch arguments and environment) and consumers (`MCPClient`, usage
    /// queries) read from here, keeping both sides pointed at the same port.
    var currentPort: Int {
        let configured = mcpConfig?.port ?? 0
        // An explicitly configured port is always authoritative and bypasses the
        // cache — config changes should take effect immediately
        if configured > 0 { return configured }

        portLock.lock()
        defer { portLock.unlock() }
        if let cachedPort { return cachedPort }
        // A self-managed service records its port; prefer it over bind probing.
        if let recorded = PortProbe.recordedPort(service: PortProbe.Service.mcp) {
            cachedPort = recorded
            return recorded
        }
        let detected = PortProbe.detectAvailable(startingFrom: PortProbe.Base.mcp)
        cachedPort = detected
        return detected
    }

    private var maxRestarts: Int {
        mcpConfig?.maxRestarts ?? 3
    }

    private var restartDelaySec: Double {
        Double(mcpConfig?.restartDelayMs ?? 2000) / 1000.0
    }

    /// Script-specific environment variables (the common part comes from
    /// PythonScriptRunner.baseEnvironment()). Read live — PythonDaemon calls
    /// this property through the environment closure on every launch.
    private var serverEnvironment: [String: String] {
        var overrides: [String: String] = [:]
        overrides[GatewayRuntimeContract.mcpPortEnv] = String(currentPort)

        overrides[GatewaySummarizeContract.memoryServerURLEnv] = HTTP.localBaseURL(port: currentPort)
        return PythonScriptRunner.environment(overrides: overrides)
    }

    /// Reset the pre-flight cache (called after a config reload; the next start re-checks).
    private func resetPrefetch() {
        cachedServerPath = nil
        pythonChecked = false
        pythonAvailable = false
    }

    // MARK: - Public API

    /// - Parameter reuseIfHealthy: true on cold start (app launch) — if the port
    ///   is already held by a healthy server, reuse it (an orphaned process
    ///   reparented to launchd still listens on the port, so a fresh spawn would
    ///   fail to bind). forceRestart/restart pass false — there the user expects
    ///   a real restart to apply the new config, and reusing the old process
    ///   would silently ignore it.
    func start(reuseIfHealthy: Bool = true) {
        guard mcpConfig?.enabled ?? false else {
            log("[MCP] Disabled by config, skipping")
            return
        }

        // Re-check on every start (config may have changed)
        guard pythonCheck() else {
            state = .crashed
            return
        }

        let daemon = ensureDaemon()
        state = .initializing
        // Reuse when the port is held by a healthy server, avoiding duplicate
        // spawns that race for the port
        daemon.start(reuseIfHealthy: reuseIfHealthy)
    }

    /// Force a restart (called on config reload, regardless of current state).
    /// Delegates to PythonDaemon.forceRestart(): stop the old process → wait for
    /// it to die → actually spawn. port/scriptPath are read live through closures,
    /// so a new config applies without rebuilding the daemon.
    func forceRestart() {
        log("[MCP] Force restart (config reload)")
        resetPrefetch()
        guard let daemon else {
            log("[MCP] No daemon, cold start instead")
            start(reuseIfHealthy: false)
            return
        }
        daemon.forceRestart()
    }

    func stop() {
        daemon?.stop()
    }

    /// App termination only: waits for the child to die so it is not reparented to launchd.
    func stopAndWait() {
        daemon?.stopAndWait()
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

    // MARK: - Daemon assembly

    /// Create (or reuse) the PythonDaemon and wire up state callbacks.
    /// The daemon lifecycle (start / crash restart / health check / stop) is
    /// self-managed by PythonDaemon.
    private func ensureDaemon() -> PythonDaemon {
        if let daemon { return daemon }

        let config = PythonDaemon.Config(
            arguments: {
                PythonScriptRunner.bootstrapArguments(for: GatewayEntry.server)
            },
            port: { [weak self] in
                // The fallback value shares its source with PortProbe.Base.mcp,
                // so the two literals cannot drift apart
                self?.currentPort ?? PortProbe.Base.mcp
            },
            healthPath: GatewayRuntimeContract.healthPath,
            // Reject another service reusing the same port
            service: GatewayRuntimeContract.mcpExpectedService,
            readySignals: GatewayRuntimeContract.mcpReadySignals,
            maxRestarts: maxRestarts,
            restartDelaySec: restartDelaySec,
            environment: { [weak self] in
                self?.serverEnvironment ?? [:]
            },
            logTag: "MCP",
        )
        let daemon = PythonDaemon(config: config)
        daemon.onStateChange = { [weak self] daemonState in
            self?.applyDaemonState(daemonState)
        }
        daemon.onMaxRestarts = { [weak self] _ in
            self?.notifyCrash()
        }
        self.daemon = daemon
        return daemon
    }

    /// Map PythonDaemon's generic state onto MCP's own 5-state State and broadcast it.
    private func applyDaemonState(_ daemonState: PythonDaemon.State) {
        switch daemonState {
        case .starting:
            state = .initializing
        case .running:
            state = .running
            PortProbe.recordState(service: PortProbe.Service.mcp, port: currentPort)
        case .restarting:
            state = .restarting
        case .crashed:
            state = .crashed
            PortProbe.clearState(service: PortProbe.Service.mcp)
        case .stopped:
            state = .stopped
            PortProbe.clearState(service: PortProbe.Service.mcp)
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
