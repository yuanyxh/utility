import AppKit
import Foundation

/// Manages the lifecycle of the token_proxy.py child process.
/// Starts after MCP starts, restarts automatically on crash, stops on exit.
/// Process lifecycle (launch / crash restart / health check / stop) is delegated to PythonDaemon;
/// this class only handles business decisions: State semantics, event broadcast, config reading, HTTP query API.
final class TokenProxyManager {
    static let shared = TokenProxyManager()

    enum State: String {
        case stopped, running, crashed
    }

    private(set) var state: State = .stopped {
        didSet {
            guard oldValue != state else { return }
            EventBus.shared.publish(AppEvent.tokenProxyStateChanged, payload: state.rawValue)
        }
    }

    private var daemon: PythonDaemon?

    private var proxyConfig: ModelProxyConfig? {
        ConfigManager.shared.config.modelProxy
    }

    /// Auto-detected port (used only when the `port` config is 0).
    ///
    /// **Must be cached**: port probing is a bind test, and once the proxy is up it occupies that port
    /// itself, so probing again skips it and returns the next one (8613 -> 8614). This used to be a computed
    /// property that "re-probed on every access", causing `fetchTodaySummary()` to hit the wrong port whenever
    /// the proxy was running, so the menu bar's today usage was always empty.
    private var cachedPort: Int?
    private let portLock = NSLock()

    /// The port actually used for this run. The server side (daemon launch arguments and environment variables) and
    /// the query side (`fetchTodaySummary`) share the same source, keeping both sides consistent.
    var currentPort: Int {
        let configured = proxyConfig?.port ?? 0
        // An explicitly configured port is always authoritative and does not go through the cache -- user config changes should take effect immediately
        if configured > 0 { return configured }

        portLock.lock()
        defer { portLock.unlock() }
        if let cachedPort { return cachedPort }
        // A self-managed service records its port; prefer it over bind probing.
        if let recorded = PortProbe.recordedPort(service: PortProbe.Service.tokenProxy) {
            cachedPort = recorded
            return recorded
        }
        let detected = PortProbe.detectAvailable(startingFrom: PortProbe.Base.tokenProxy)
        cachedPort = detected
        return detected
    }

    /// Upstream API address: modelProxy.url -> ai.baseURL
    private var upstreamURL: String {
        if let url = proxyConfig?.url, !url.isEmpty { return url }
        let ai = ConfigManager.shared.config.ai
        if !ai.baseURL.isEmpty { return ai.baseURL }
        return ""
    }

    /// Proxy runtime overrides; config values come from agent-gateway.yaml.
    private var proxyEnvironment: [String: String] {
        var overrides: [String: String] = [:]
        overrides[GatewayRuntimeContract.proxyPortEnv] = String(currentPort)
        return PythonScriptRunner.environment(overrides: overrides)
    }

    /// Non-nil when the proxy is enabled without a classifier model override.
    static func classifierConfigError(_ proxy: ModelProxyConfig?) -> String? {
        guard let proxy, proxy.enabled else { return nil }
        let model = proxy.classifierModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? "modelProxy.enabled requires modelProxy.classifierModel" : nil
    }

    // MARK: - Public

    func start() {
        guard state == .stopped || state == .crashed else { return }
        guard proxyConfig?.enabled == true else {
            debugLog("[TokenProxy] Disabled by config")
            return
        }
        if let error = Self.classifierConfigError(proxyConfig) {
            debugLog("[TokenProxy] Refusing to start: \(error)")
            return
        }
        guard !upstreamURL.isEmpty else {
            debugLog("[TokenProxy] No upstream URL configured")
            return
        }
        guard let daemon = ensureDaemon() else {
            debugLog("[TokenProxy] token_proxy.py not found")
            state = .crashed
            return
        }
        daemon.start(reuseIfHealthy: false)
    }

    func stop() {
        daemon?.stop()
    }

    /// App termination only: waits for the child to die so it is not reparented to launchd.
    func stopAndWait() {
        daemon?.stopAndWait()
    }

    func forceRestart() {
        guard proxyConfig?.enabled == true else { return }
        if let error = Self.classifierConfigError(proxyConfig) {
            debugLog("[TokenProxy] Refusing to restart: \(error)")
            return
        }
        guard !upstreamURL.isEmpty else { return }
        guard let daemon = ensureDaemon() else {
            state = .crashed
            return
        }
        daemon.forceRestart()
    }

    // MARK: - Query API (called by the menu bar)

    struct TodaySummary: Codable {
        var input_tokens: Int = 0
        var output_tokens: Int = 0
        var cache_read_tokens: Int = 0
        var total_requests: Int = 0
        var invalid_requests: Int = 0
    }

    func fetchTodaySummary() async -> TodaySummary {
        // Must use currentPort (the cached value): with a freshly re-probed port, while the proxy is running it
        // occupies 8613 itself and probes 8614, so the request cannot reach its own query endpoint.
        guard let url = HTTP.localURL(port: currentPort, path: GatewayProxyContract.usageSummaryPath) else {
            return TodaySummary()
        }
        do {
            let (data, _) = try await URLSessionManager.shared.directSession.data(from: url)
            return try JSONDecoder().decode(TodaySummary.self, from: data)
        } catch {
            return TodaySummary()
        }
    }

    // MARK: - Daemon assembly

    private func ensureDaemon() -> PythonDaemon? {
        if let daemon { return daemon }
        var config = PythonDaemon.Config(
            // The entry is fixed; the port may change on config reload, so it stays a closure
            arguments: {
                PythonScriptRunner.bootstrapArguments(for: GatewayEntry.tokenProxy)
            },
            port: { [weak self] in
                // The fallback value shares the same source as PortProbe.Base.tokenProxy, avoiding two literals drifting apart
                self?.currentPort ?? PortProbe.Base.tokenProxy
            },
            healthPath: GatewayRuntimeContract.healthPath,
            service: nil,  // token_proxy does not validate the service field
            readySignals: [],  // silent launch, health-check directly
            environment: { [weak self] in
                self?.proxyEnvironment ?? [:]
            },
            logTag: "TokenProxy",
        )
        // Crash restart parameters are synonymous with the mcp section and read from config -- previously hardcoded
        // as 3 / 2.0, inconsistent with MCPProcessManager reading config, and changing one while forgetting the other would diverge
        if let proxy = proxyConfig {
            config.maxRestarts = proxy.maxRestarts
            config.restartDelaySec = Double(proxy.restartDelayMs) / 1000.0
        }
        let daemon = PythonDaemon(config: config)
        daemon.onStateChange = { [weak self] daemonState in
            self?.applyDaemonState(daemonState)
        }
        daemon.onMaxRestarts = { _ in
            debugLog("[TokenProxy] Crashed (reached max restarts)")
        }
        self.daemon = daemon
        return daemon
    }

    /// Map the PythonDaemon generic state to TokenProxy's own State and broadcast.
    /// TokenProxy has no starting/restarting intermediate state -- it keeps the status quo while starting, until running.
    private func applyDaemonState(_ daemonState: PythonDaemon.State) {
        switch daemonState {
        case .running:
            state = .running
        case .crashed:
            state = .crashed
        case .stopped:
            state = .stopped
        case .starting, .restarting:
            break
        }
    }
}
