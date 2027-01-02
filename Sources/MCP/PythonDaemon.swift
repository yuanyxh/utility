import Foundation

final class HealthWatch: @unchecked Sendable {
    static let steadyFailureLimit = 5
    private let lock = NSLock()
    private var failures = 0
    private var steady: Bool
    private let startupLimit: Int

    init(steady: Bool, startupLimit: Int) {
        self.steady = steady
        self.startupLimit = startupLimit
    }

    func markHealthy() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        failures = 0
        if steady { return false }
        steady = true
        return true
    }

    func recordFailure() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        failures += 1
        return steady ? failures >= Self.steadyFailureLimit : failures > startupLimit
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

enum PythonEndpoint {
    case http(port: () -> Int, path: String)
    case uds(socketPath: () -> String?, tenant: () -> UnixSocketIPC.Tenant)
    case injectable(PythonHealthProbe)

    var probe: PythonHealthProbe {
        switch self {
        case .http(let port, let path):
            HTTPPythonHealthProbe(port: { port() }, path: path)
        case .uds(let socketPath, let tenant):
            UDSPythonHealthProbe(socketPath: { socketPath() }, tenant: { tenant() })
        case .injectable(let probe):
            probe
        }
    }

    var httpPort: Int? {
        if case .http(let port, _) = self { return port() }
        return nil
    }

    var socketPath: String? {
        if case .uds(let socketPath, _) = self { return socketPath() }
        return nil
    }

    var isAvailable: Bool {
        switch self {
        case .http(let port, _):
            return port() > 0
        case .uds(let socketPath, _):
            return !(socketPath() ?? "").isEmpty
        case .injectable:
            return true
        }
    }

    var description: String {
        switch self {
        case .http(let port, _):
            return "port \(port())"
        case .uds(let socketPath, _):
            return "socket \(socketPath() ?? "<unset>")"
        case .injectable:
            return "injected"
        }
    }
}

protocol PythonDaemonControlling: AnyObject {
    var state: PythonDaemon.State { get }
    var onStateChange: ((PythonDaemon.State) -> Void)? { get set }
    var onMaxRestarts: ((Int) -> Void)? { get set }
    func start(reuseIfHealthy: Bool)
    func stop()
    func stopAndWait(timeout: TimeInterval)
    func forceRestart()
}

/// Resident Python process daemon: launch, crash restart, health probe, stop.
final class PythonDaemon: PythonDaemonControlling, @unchecked Sendable {
    struct Config {
        var entry: String
        var executablePath = PythonScriptRunner.pythonVenvPath
        var arguments: () -> [String]
        var endpoint: PythonEndpoint
        var service: String?
        var readySignals: [String] = []
        var maxRestarts = 3
        var restartDelaySec: TimeInterval = 2.0
        var stopTimeoutSec: TimeInterval = 4.0
        var healthCheckMaxRetries = 20
        var healthCheckIntervalSec: TimeInterval = 0.5
        var environment: () -> [String: String]
        var logTag = "PythonDaemon"

        static func make(
            entry: String,
            port: (() -> Int)? = nil,
            socketPath: (() -> String?)? = nil,
            endpoint: PythonEndpoint? = nil,
            service: String?,
            readySignals: [String] = [],
            maxRestarts: Int = 3,
            restartDelaySec: TimeInterval = 2.0,
            stopTimeoutSec: TimeInterval = 4.0,
            healthCheckMaxRetries: Int = 20,
            environment: @escaping () -> [String: String],
            logTag: String
        ) -> Config {
            let resolvedEndpoint: PythonEndpoint
            if let endpoint {
                resolvedEndpoint = endpoint
            } else if let socketPath {
                resolvedEndpoint = .uds(
                    socketPath: socketPath,
                    tenant: { .local() }
                )
            } else {
                resolvedEndpoint = .http(
                    port: port ?? { 0 },
                    path: GatewayRuntimeContract.healthPath
                )
            }
            return Config(
                entry: entry,
                arguments: { PythonScriptRunner.bootstrapArguments(for: entry) },
                endpoint: resolvedEndpoint,
                service: service,
                readySignals: readySignals,
                maxRestarts: maxRestarts,
                restartDelaySec: restartDelaySec,
                stopTimeoutSec: stopTimeoutSec,
                healthCheckMaxRetries: healthCheckMaxRetries,
                environment: environment,
                logTag: logTag
            )
        }
    }

    enum State: String {
        case stopped, starting, running, restarting, crashed
    }

    private(set) var state: State = .stopped {
        didSet {
            guard oldValue != state else { return }
            let changed = state
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?(changed)
            }
        }
    }

    var onStateChange: ((State) -> Void)?
    var onMaxRestarts: ((Int) -> Void)?

    private static let readyBufferLimit = 64 * 1024

    private var process: Process?
    private var adoptedPID: Int32?
    private var healthCheckTimer: Timer?
    private var readyTimer: Timer?
    private var healthCheckRunning = false
    private var healthFailureHandled = false
    private var healthCheckGeneration = 0
    private var readyPipe: FileHandle?
    private var launchGeneration = 0
    private var restartScheduled = false
    private var crashCount = 0
    private var isStopping = false
    private let lifecycleQueue = DispatchQueue(label: "python-daemon-lifecycle")
    private let config: Config

    init(config: Config) {
        self.config = config
    }

    static func assemble(
        config: Config,
        onStateChange: @escaping (State) -> Void,
        onMaxRestarts: @escaping (Int) -> Void
    ) -> PythonDaemon {
        let daemon = PythonDaemon(config: config)
        daemon.onStateChange = onStateChange
        daemon.onMaxRestarts = onMaxRestarts
        return daemon
    }

    var isRunning: Bool {
        process?.isRunning ?? false
    }

    var processIdentifier: Int32? {
        process?.processIdentifier
    }

    func probeExistingServer() -> Bool {
        config.endpoint.probe.checkSync(service: config.service)
    }

    // MARK: - Lifecycle

    func start(reuseIfHealthy: Bool = true) {
        lifecycleQueue.async { [weak self] in
            guard let self else { return }
            isStopping = false
            restartScheduled = false
            if reuseIfHealthy, config.endpoint.isAvailable, probeExistingServer() {
                if let pid = matchingOccupantPID() {
                    adoptedPID = pid
                    state = .running
                    debugLog("[\(config.logTag)] Adopting healthy process PID \(pid) on \(config.endpoint.description)")
                    return
                }
                debugLog("[\(config.logTag)] Healthy endpoint is not this role entry; replacing occupant")
                terminateOrphan()
            }
            launchProcess()
        }
    }

    func stop() {
        lifecycleQueue.async { [weak self] in
            self?.stopSync()
        }
    }

    func stopAndWait(timeout: TimeInterval = 6.0) {
        let budget = max(0.5, timeout)
        let done = DispatchSemaphore(value: 0)
        lifecycleQueue.async { [weak self] in
            guard let self else {
                done.signal()
                return
            }
            let grace = max(0.2, min(config.stopTimeoutSec, budget - 1.2))
            stopSync(grace: grace)
            done.signal()
        }
        if done.wait(timeout: .now() + budget) == .timedOut {
            debugLog("[\(config.logTag)] Stop did not finish within \(budget)s")
        }
    }

    func forceRestart() {
        lifecycleQueue.async { [weak self] in
            guard let self else { return }
            let hadOwnedProcess = process != nil || adoptedPID != nil
            stopSync()
            if !hadOwnedProcess {
                terminateOrphan()
            }
            crashCount = 0
            launchProcess()
        }
    }

    func restart() {
        lifecycleQueue.async { [weak self] in
            guard let self else { return }
            stopSync()
            launchProcess()
        }
    }

    // MARK: - Internal

    private func stopSync(grace: TimeInterval? = nil) {
        isStopping = true
        restartScheduled = false
        cleanupHealthTracking()
        let wait = max(0.2, min(config.stopTimeoutSec, grace ?? config.stopTimeoutSec))
        if let proc = process {
            proc.terminate()
            let deadline = DispatchTime.now() + wait
            while proc.isRunning, .now() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            if proc.isRunning {
                debugLog(
                    "[\(config.logTag)] PID \(proc.processIdentifier) ignored SIGTERM, sending SIGKILL"
                )
                kill(proc.processIdentifier, SIGKILL)
                let killDeadline = DispatchTime.now() + 1.2
                while proc.isRunning, .now() < killDeadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if proc.isRunning {
                    debugLog("[\(config.logTag)] PID \(proc.processIdentifier) survived SIGKILL")
                }
            }
            if process?.processIdentifier == proc.processIdentifier {
                process = nil
            }
        }
        if let pid = adoptedPID {
            adoptedPID = nil
            terminateAdoptedPID(pid, wait: wait)
        }
        state = .stopped
    }

    private func cleanupHealthTracking() {
        DispatchQueue.main.async { [weak self] in
            self?.healthCheckTimer?.invalidate()
            self?.healthCheckTimer = nil
            self?.readyTimer?.invalidate()
            self?.readyTimer = nil
        }
        if let handle = readyPipe {
            handle.readabilityHandler = nil
            readyPipe = nil
        }
    }

    private func terminateAdoptedPID(_ pid: Int32, wait: TimeInterval) {
        kill(pid, SIGTERM)
        let deadline = DispatchTime.now() + wait
        while processAlive(pid), .now() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if processAlive(pid) {
            kill(pid, SIGKILL)
        }
    }

    private func matchingOccupantPID() -> Int32? {
        if let port = config.endpoint.httpPort {
            for pid in listeningPIDs(port: port)
            where processCommand(pid: pid).contains(config.entry) {
                return pid
            }
            return nil
        }
        if let socketPath = config.endpoint.socketPath {
            return runtimeStatePID(matching: socketPath)
        }
        return nil
    }

    private func runtimeStatePID(matching socketPath: String) -> Int32? {
        guard let service = config.service else { return nil }
        let url = AppPaths.configDir
            .appendingPathComponent(GatewayRuntimeContract.runtimeDir)
            .appendingPathComponent("\(service).json")
        guard let data = try? Data(contentsOf: url),
            let object = try? ConfigValue.loadJSON(data),
            let pid = object[GatewayRuntimeContract.statePIDField]?.flexibleIntValue,
            pid > 0
        else { return nil }
        let command = processCommand(pid: Int32(pid))
        guard command.contains(config.entry) || command.contains(socketPath) else {
            return nil
        }
        return Int32(pid)
    }

    private func terminateOrphan() {
        if let port = config.endpoint.httpPort {
            terminatePortOccupant(port: port)
        } else if let socketPath = config.endpoint.socketPath {
            terminateRuntimeStateOccupant(socketPath: socketPath)
        }
    }

    private func terminatePortOccupant(port: Int) {
        for pid in listeningPIDs(port: port) {
            kill(pid, SIGTERM)
        }
        let deadline = DispatchTime.now() + 3.0
        while .now() < deadline, !listeningPIDs(port: port).isEmpty {
            Thread.sleep(forTimeInterval: 0.1)
        }
        for pid in listeningPIDs(port: port) {
            kill(pid, SIGKILL)
        }
    }

    private func terminateRuntimeStateOccupant(socketPath: String) {
        guard let service = config.service else { return }
        let url = AppPaths.configDir
            .appendingPathComponent(GatewayRuntimeContract.runtimeDir)
            .appendingPathComponent("\(service).json")
        guard let data = try? Data(contentsOf: url),
            let object = try? ConfigValue.loadJSON(data),
            let pid = object[GatewayRuntimeContract.statePIDField]?.flexibleIntValue,
            pid > 0
        else { return }
        let command = processCommand(pid: Int32(pid))
        guard command.contains(config.entry) || command.contains(socketPath) else { return }
        kill(pid_t(pid), SIGTERM)
        let deadline = DispatchTime.now() + 3.0
        while .now() < deadline, processAlive(Int32(pid)) {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if processAlive(Int32(pid)) {
            kill(pid_t(pid), SIGKILL)
        }
    }

    private func processCommand(pid: Int32) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-p", String(pid), "-o", "command="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func processAlive(_ pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    private func listeningPIDs(port: Int) -> [Int32] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-ti:\(port)", "-sTCP:LISTEN"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            debugLog("[\(config.logTag)] lsof call failed: \(error.localizedDescription)")
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
    }

    private func launchProcess() {
        isStopping = false
        restartScheduled = false
        adoptedPID = nil
        launchGeneration += 1
        let generation = launchGeneration
        cleanupHealthTracking()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: config.executablePath)
        proc.arguments = config.arguments()
        proc.environment = config.environment()

        proc.terminationHandler = { [weak self] p in
            guard let self else { return }
            let reason = p.terminationReason
            let status = p.terminationStatus
            lifecycleQueue.async { [weak self] in
                guard let self else { return }
                if process !== p { return }
                process = nil
                if isStopping || restartScheduled || state == .crashed { return }
                if reason == .uncaughtSignal || status != 0 {
                    debugLog(
                        "[\(config.logTag)] Process exited unexpectedly (status \(status))"
                    )
                    scheduleRestart()
                } else {
                    state = .stopped
                }
            }
        }

        do {
            state = .starting
            let stderrPipe = Pipe()
            proc.standardError = config.readySignals.isEmpty ? FileHandle.nullDevice : stderrPipe
            proc.standardOutput = FileHandle.nullDevice
            try proc.run()
            process = proc
            debugLog("[\(config.logTag)] Started (PID \(proc.processIdentifier))")
            if config.readySignals.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    guard let self, generation == launchGeneration else { return }
                    startHealthCheck()
                }
            } else {
                waitForReady(pipe: stderrPipe, process: proc, generation: generation)
            }
        } catch {
            debugLog("[\(config.logTag)] Failed to launch: \(error.localizedDescription)")
            state = .crashed
        }
    }

    func scheduleRestart() {
        guard !isStopping, !restartScheduled else { return }
        restartScheduled = true
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        crashCount += 1
        let count = crashCount
        debugLog("[\(config.logTag)] Restart scheduled (\(count)/\(config.maxRestarts))")
        if count >= config.maxRestarts {
            state = .crashed
            DispatchQueue.main.async {
                self.onMaxRestarts?(self.config.maxRestarts)
            }
            return
        }
        state = .restarting
        DispatchQueue.main.asyncAfter(deadline: .now() + config.restartDelaySec) { [weak self] in
            self?.lifecycleQueue.async {
                guard let self, !self.isStopping, self.restartScheduled else { return }
                self.restartScheduled = false
                if let proc = self.process, proc.isRunning {
                    kill(proc.processIdentifier, SIGKILL)
                }
                self.process = nil
                self.adoptedPID = nil
                if self.config.endpoint.isAvailable, self.probeExistingServer(),
                    let pid = self.matchingOccupantPID()
                {
                    self.adoptedPID = pid
                    self.crashCount = 0
                    self.state = .running
                    DispatchQueue.main.async { [weak self] in
                        self?.startHealthCheck()
                    }
                    debugLog("[\(self.config.logTag)] Adopted healthy process PID \(pid) after restart")
                } else {
                    self.launchProcess()
                }
            }
        }
    }

    private func waitForReady(pipe: Pipe, process proc: Process, generation: Int) {
        let handle = pipe.fileHandleForReading
        readyPipe = handle
        var buffer = Data()
        let readyFlag = LockedFlag()
        let timeout = max(
            1.0,
            Double(max(1, config.healthCheckMaxRetries)) * config.healthCheckIntervalSec
        )
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.readyTimer?.invalidate()
            self.readyTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) {
                [weak self] _ in
                guard let self else { return }
                self.lifecycleQueue.async {
                    guard generation == self.launchGeneration, self.process === proc,
                        self.state == .starting, !self.isStopping, !readyFlag.get()
                    else { return }
                    debugLog("[\(self.config.logTag)] Readiness signal timed out")
                    handle.readabilityHandler = nil
                    if self.readyPipe === handle { self.readyPipe = nil }
                    self.scheduleRestart()
                    if proc.isRunning { proc.terminate() }
                }
            }
        }
        handle.readabilityHandler = { [weak self] handle in
            guard let self else {
                handle.readabilityHandler = nil
                return
            }
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                if self.readyPipe === handle { self.readyPipe = nil }
                return
            }
            guard !readyFlag.get() else { return }
            buffer.append(data)
            if buffer.count > Self.readyBufferLimit {
                buffer = Data(buffer.suffix(Self.readyBufferLimit))
            }
            guard let output = String(data: buffer, encoding: .utf8) else { return }
            guard config.readySignals.contains(where: { output.contains($0) }) else { return }
            readyFlag.set()
            DispatchQueue.main.async { [weak self] in
                self?.readyTimer?.invalidate()
                self?.readyTimer = nil
            }
            lifecycleQueue.async { [weak self] in
                guard let self, generation == self.launchGeneration, !self.isStopping else {
                    return
                }
                DispatchQueue.main.async { [weak self] in
                    self?.startHealthCheck()
                }
            }
        }
    }

    private func startHealthCheck(steady: Bool = false) {
        healthCheckTimer?.invalidate()
        healthCheckTimer = nil
        healthCheckGeneration &+= 1
        let generation = healthCheckGeneration
        healthCheckRunning = false
        healthFailureHandled = false
        guard config.endpoint.isAvailable else { return }
        let watch = HealthWatch(
            steady: steady,
            startupLimit: max(1, config.healthCheckMaxRetries)
        )
        let interval =
            steady
            ? max(2.0, config.healthCheckIntervalSec * 4)
            : config.healthCheckIntervalSec

        healthCheckTimer = Timer.scheduledTimer(
            withTimeInterval: interval, repeats: true,
        ) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                guard generation == self.healthCheckGeneration else { return }
                if self.healthCheckRunning || self.healthFailureHandled { return }
                self.healthCheckRunning = true
                let healthy = await checkHealth()
                guard generation == self.healthCheckGeneration else { return }
                self.healthCheckRunning = false
                guard !self.healthFailureHandled else { return }
                if healthy {
                    self.lifecycleQueue.async { [weak self] in
                        guard let self, !self.isStopping else { return }
                        self.crashCount = 0
                        if self.state != .running {
                            self.state = .running
                            debugLog("[\(self.config.logTag)] Server ready")
                        }
                    }
                    if watch.markHealthy() {
                        self.healthFailureHandled = true
                        timer.invalidate()
                        if self.healthCheckTimer === timer { self.healthCheckTimer = nil }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, !self.isStopping else { return }
                            self.startHealthCheck(steady: true)
                        }
                    }
                } else if watch.recordFailure() {
                    self.healthFailureHandled = true
                    timer.invalidate()
                    if self.healthCheckTimer === timer { self.healthCheckTimer = nil }
                    self.lifecycleQueue.async { [weak self] in
                        guard let self, !self.isStopping, !self.restartScheduled else {
                            return
                        }
                        debugLog("[\(self.config.logTag)] Health watchdog declared process unhealthy")
                        self.handleHealthFailure()
                    }
                }
            }
        }
    }

    private func handleHealthFailure() {
        guard !isStopping, !restartScheduled else { return }
        if let proc = process, proc.isRunning {
            scheduleRestart()
            proc.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                guard proc.isRunning else { return }
                kill(proc.processIdentifier, SIGKILL)
            }
            return
        }
        if let pid = adoptedPID {
            adoptedPID = nil
            scheduleRestart()
            terminateAdoptedPID(pid, wait: 1.0)
            return
        }
        scheduleRestart()
    }

    @MainActor
    private func checkHealth() async -> Bool {
        await config.endpoint.probe.checkAsync(service: config.service)
    }
}

func isHealthyBody(_ data: Data, service: String?) -> Bool {
    guard let json = try? ConfigValue.loadJSON(data),
        let status = json[ProtocolConventions.Health.statusField]?.stringValue
    else {
        return false
    }
    let degradedEdge =
        status == ProtocolConventions.Health.statusDegraded
        && service == GatewayRuntimeContract.gatewayEdgeExpectedService
    guard status == ProtocolConventions.Health.statusOk || degradedEdge else {
        return false
    }
    if status == ProtocolConventions.Health.statusOk,
        let ready = json["ready"], ready.boolValue != true
    {
        return false
    }
    return service == nil
        || json[ProtocolConventions.Health.serviceField]?.stringValue == service
}
