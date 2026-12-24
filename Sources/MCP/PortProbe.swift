import Foundation

/// Local port probing — a resident service picks an available port when its
/// configured port is 0 (auto-detect).
///
/// It exists as its own utility for two reasons:
///
/// 1. This logic was previously duplicated verbatim across `MCPProcessManager`
///    and `TokenProxyManager` (37 lines, differing only in a start-port constant).
/// 2. The port **must be resolved exactly once and cached**. Probing works by a
///    bind test, and once the service is up it already holds that port — probing
///    again skips it and returns the next free port (9001 → 9002). Consumers
///    (`MCPClient`, usage queries) must read the same value as the server, so
///    resolution is funneled into a cached property on each Manager; see
///    `MCPProcessManager.currentPort`.
enum PortProbe {
    /// Default start port for each service.
    enum Base {
        static let gatewayEdge = GatewayRuntimeContract.gatewayEdgeBasePort
        static let tokenProxy = GatewayRuntimeContract.proxyBasePort
    }

    /// Runtime-state file names, matching `daemon.SERVICE_*` on the Python side.
    enum Service {
        static let gatewayEdge = GatewayRuntimeContract.gatewayEdgeService
        static let tokenProxy = GatewayRuntimeContract.proxyService
    }

    /// Finds the first bindable port at or after `startPort`, trying up to 100.
    ///
    /// Returns `startPort` when all are taken: letting the real bind fail and
    /// report an error is easier to diagnose than silently returning a value
    /// that "passed probing" but is not actually usable.
    static func detectAvailable(startingFrom startPort: Int) -> Int {
        for port in startPort..<startPort + 100 where isAvailable(port) {
            return port
        }
        return startPort
    }

    /// Port recorded by a self-managed Python service in `<config>/runtime/<service>.json`.
    ///
    /// A stale file is ignored: the recorded PID must still be alive. Explicit config and the
    /// cached value are consulted before this, so it only supplies auto-detected ports.
    static func stateFileURL(service: String) -> URL {
        AppPaths.configDir
            .appendingPathComponent(GatewayRuntimeContract.runtimeDir)
            .appendingPathComponent("\(service).json")
    }

    static func recordedPort(service: String) -> Int? {
        let url = stateFileURL(service: service)
        guard let data = try? Data(contentsOf: url),
            let object = try? ConfigValue.loadJSON(data),
            let port = object[GatewayRuntimeContract.statePortField]?.flexibleIntValue,
            port > 0,
            let pid = object[GatewayRuntimeContract.statePIDField]?.flexibleIntValue,
            isAlive(pid)
        else { return nil }
        return port
    }

    /// Mirrors the Python daemon's runtime file so the CLI can find an auto port.
    static func recordState(service: String, port: Int, pid: Int = Int(getpid())) {
        let url = stateFileURL(service: service)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload: ConfigValue = .object([
            GatewayRuntimeContract.stateServiceField: .string(service),
            GatewayRuntimeContract.statePortField: .int(port),
            GatewayRuntimeContract.statePIDField: .int(pid),
            GatewayRuntimeContract.stateStartedAtField: .double(Date().timeIntervalSince1970),
        ])
        guard let data = try? payload.jsonData(pretty: false, sortedKeys: true) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clearState(service: String) {
        let url = stateFileURL(service: service)
        try? FileManager.default.removeItem(at: url)
    }

    private static func isAlive(_ pid: Int) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid_t(pid), 0) == 0 { return true }
        return errno == EPERM
    }

    /// Whether the port can be bound on local 127.0.0.1. Binds without listening.
    static func isAvailable(_ port: Int) -> Bool {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = HTTP.localHost.withCString { inet_addr($0) }

        let socketfd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(socketfd) }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(socketfd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return bindResult == 0
    }
}
