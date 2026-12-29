import CryptoKit
import Foundation

/// UDS path derivation shared with gateway `services/ipc/transport.py`.
enum GatewaySocketPath {
    static let maxBytes = 100

    static func derive(
        root: String,
        tenantID: String,
        role: String,
        uid: uid_t = getuid()
    ) -> String {
        var normalized = root
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        let candidate = normalized + "/run/\(role).sock"
        if candidate.utf8.count <= maxBytes { return candidate }
        let input = tenantID + "\0" + normalized
        let digest = SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let suffix = String(digest.prefix(12))
        return "/tmp/agent-gateway-\(uid)/\(role)-\(suffix).sock"
    }
}

enum GatewayRole: String, CaseIterable {
    case memoryWorker
    case schedulerWorker
    case gatewayEdge

    static let startupOrder: [GatewayRole] = [.memoryWorker, .schedulerWorker, .gatewayEdge]

    var entry: String {
        switch self {
        case .memoryWorker: return GatewayEntry.memoryWorker
        case .schedulerWorker: return GatewayEntry.schedulerWorker
        case .gatewayEdge: return GatewayEntry.gatewayEdge
        }
    }

    var serviceName: String {
        switch self {
        case .memoryWorker: return GatewayRuntimeContract.memoryWorkerService
        case .schedulerWorker: return GatewayRuntimeContract.schedulerWorkerService
        case .gatewayEdge: return GatewayRuntimeContract.gatewayEdgeService
        }
    }

    var expectedService: String? {
        switch self {
        case .memoryWorker: return GatewayRuntimeContract.memoryWorkerService
        case .schedulerWorker: return GatewayRuntimeContract.schedulerWorkerService
        case .gatewayEdge: return GatewayRuntimeContract.gatewayEdgeExpectedService
        }
    }

    var readySignals: [String] {
        switch self {
        case .memoryWorker: return GatewayRuntimeContract.memoryWorkerReadySignals
        case .schedulerWorker: return GatewayRuntimeContract.schedulerWorkerReadySignals
        case .gatewayEdge: return GatewayRuntimeContract.gatewayEdgeReadySignals
        }
    }

    var stopTimeoutSeconds: TimeInterval {
        switch self {
        case .memoryWorker: return GatewayRuntimeContract.memoryWorkerStopTimeoutSeconds
        case .schedulerWorker: return GatewayRuntimeContract.schedulerWorkerStopTimeoutSeconds
        case .gatewayEdge: return GatewayRuntimeContract.gatewayEdgeStopTimeoutSeconds
        }
    }

    var socketRelativePath: String? {
        switch self {
        case .memoryWorker: return GatewayRuntimeContract.memoryWorkerSocketRelativePath
        case .schedulerWorker: return GatewayRuntimeContract.schedulerWorkerSocketRelativePath
        case .gatewayEdge: return nil
        }
    }

    var socketPath: String? {
        guard let relative = socketRelativePath else { return nil }
        let filename = (relative as NSString).lastPathComponent
        guard filename.hasSuffix(".sock") else { return nil }
        let role = String(filename.dropLast(5))
        return GatewaySocketPath.derive(
            root: AppPaths.configDir.path,
            tenantID: GatewayRuntimeContract.defaultTenantID,
            role: role
        )
    }
}

final class GatewayProcessSupervisor {
    enum AggregateState: String {
        case stopped
        case initializing
        case running
        case degraded
        case restarting
        case crashed
    }

    struct Configuration {
        var order: [GatewayRole] = GatewayRole.startupOrder
        var configs: [GatewayRole: () -> PythonDaemon.Config]
        var factory: (PythonDaemon.Config) -> PythonDaemonControlling

        init(
            order: [GatewayRole] = GatewayRole.startupOrder,
            configs: [GatewayRole: () -> PythonDaemon.Config],
            factory: @escaping (PythonDaemon.Config) -> PythonDaemonControlling = {
                PythonDaemon(config: $0)
            }
        ) {
            self.order = order
            self.configs = configs
            self.factory = factory
        }
    }

    var onStateChange: ((AggregateState) -> Void)?
    var onRoleStateChange: ((GatewayRole, PythonDaemon.State) -> Void)?
    var onMaxRestarts: ((GatewayRole) -> Void)?

    private let configuration: Configuration
    private let lock = NSRecursiveLock()
    private var daemons: [GatewayRole: PythonDaemonControlling] = [:]
    private var roleStates: [GatewayRole: PythonDaemon.State] = [:]
    private var activeIndex = 0
    private var activeRole: GatewayRole?
    private var activeAttemptSeenStarting = false
    private var sequenceReuseIfHealthy = false
    private var started = false
    private var isStopping = true
    private var isRestarting = false
    private var hasEverRun = false
    private var lastAggregate: AggregateState = .stopped

    init(configuration: Configuration) {
        self.configuration = configuration
        for role in configuration.order {
            guard let makeConfig = configuration.configs[role] else { continue }
            let daemon = configuration.factory(makeConfig())
            daemon.onStateChange = { [weak self, weak daemon] state in
                guard daemon != nil else { return }
                self?.handle(role: role, state: state)
            }
            daemon.onMaxRestarts = { [weak self] _ in
                self?.handleMaxRestarts(role: role)
            }
            daemons[role] = daemon
            roleStates[role] = .stopped
        }
    }

    var aggregateState: AggregateState {
        lock.lock()
        defer { lock.unlock() }
        return computeAggregateLocked()
    }

    var roleStateSnapshot: [GatewayRole: PythonDaemon.State] {
        lock.lock()
        defer { lock.unlock() }
        return roleStates
    }

    var orderedRoles: [GatewayRole] {
        configuration.order.filter { daemons[$0] != nil }
    }

    func start(reuseIfHealthy: Bool = true) {
        lock.lock()
        if started {
            lock.unlock()
            return
        }
        started = true
        isStopping = false
        isRestarting = false
        hasEverRun = false
        activeIndex = 0
        activeRole = nil
        activeAttemptSeenStarting = false
        sequenceReuseIfHealthy = reuseIfHealthy
        lock.unlock()
        recomputeAndNotify()
        startActive(reuseIfHealthy: reuseIfHealthy, force: false)
    }

    func stop() {
        lock.lock()
        let targets = orderedDaemonsLocked()
        isStopping = true
        isRestarting = false
        started = false
        activeRole = nil
        activeIndex = configuration.order.count
        lock.unlock()
        for daemon in targets {
            daemon.stop()
        }
        recomputeAndNotify()
    }

    func stopAndWait(timeout: TimeInterval = 6.0) {
        lock.lock()
        let targets = orderedDaemonsLocked().reversed()
        isStopping = true
        isRestarting = false
        started = false
        activeRole = nil
        activeIndex = configuration.order.count
        lock.unlock()
        let group = DispatchGroup()
        let budget = max(0.5, timeout)
        for daemon in targets {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                daemon.stopAndWait(timeout: max(0.5, budget - 0.3))
                group.leave()
            }
        }
        if group.wait(timeout: .now() + budget) == .timedOut {
            debugLog("[GatewaySupervisor] stopAndWait exceeded \(budget)s")
        }
        recomputeAndNotify()
    }

    func forceRestart() {
        lock.lock()
        if daemons.isEmpty {
            lock.unlock()
            return
        }
        let targets = orderedDaemonsLocked().reversed()
        isStopping = false
        isRestarting = true
        started = true
        activeRole = nil
        activeIndex = configuration.order.count
        lock.unlock()
        recomputeAndNotify()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for daemon in targets {
                daemon.stopAndWait(timeout: 2.0)
            }
            DispatchQueue.main.async {
                self?.beginRestartSequence()
            }
        }
    }

    private func beginRestartSequence() {
        lock.lock()
        guard !isStopping else {
            lock.unlock()
            return
        }
        activeIndex = 0
        activeRole = nil
        activeAttemptSeenStarting = false
        sequenceReuseIfHealthy = false
        lock.unlock()
        startActive(reuseIfHealthy: false, force: true)
    }

    private func orderedDaemonsLocked() -> [PythonDaemonControlling] {
        configuration.order.compactMap { daemons[$0] }
    }

    private func startActive(reuseIfHealthy: Bool, force: Bool) {
        lock.lock()
        guard !isStopping, activeIndex < configuration.order.count else {
            let done = activeIndex >= configuration.order.count
            if done {
                activeRole = nil
                if isRestarting { isRestarting = false }
            }
            lock.unlock()
            recomputeAndNotify()
            return
        }
        let role = configuration.order[activeIndex]
        guard let daemon = daemons[role] else {
            activeIndex += 1
            lock.unlock()
            startActive(reuseIfHealthy: reuseIfHealthy, force: force)
            return
        }
        activeRole = role
        activeAttemptSeenStarting = false
        if roleStates[role] == .stopped {
            roleStates[role] = .starting
        }
        lock.unlock()
        recomputeAndNotify()
        if force {
            daemon.forceRestart()
        } else {
            daemon.start(reuseIfHealthy: reuseIfHealthy)
        }
    }

    private func handle(role: GatewayRole, state: PythonDaemon.State) {
        var next: (() -> Void)?
        var aggregate: AggregateState?
        lock.lock()
        roleStates[role] = state
        if role == .gatewayEdge, state == .running {
            hasEverRun = true
        }
        if let active = activeRole, active == role, !isStopping {
            if state == .starting {
                activeAttemptSeenStarting = true
            }
            let advance: Bool
            switch state {
            case .running, .crashed:
                advance = true
            case .stopped:
                advance = activeAttemptSeenStarting
            case .starting, .restarting:
                advance = false
            }
            if advance, activeIndex < configuration.order.count {
                activeIndex += 1
                activeAttemptSeenStarting = false
                if activeIndex >= configuration.order.count {
                    activeRole = nil
                    if isRestarting { isRestarting = false }
                } else {
                    let nextRole = configuration.order[activeIndex]
                    activeRole = nextRole
                    next = { [weak self] in
                        guard let self else { return }
                        self.startActive(
                            reuseIfHealthy: self.sequenceReuseSnapshot(),
                            force: self.isRestartingSnapshot()
                        )
                    }
                }
            }
        }
        aggregate = computeAggregateLocked()
        let changed = aggregate != lastAggregate
        if changed { lastAggregate = aggregate ?? lastAggregate }
        lock.unlock()
        deliverRoleCallback(role: role, state: state)
        if let next {
            next()
        }
        if changed, let aggregate {
            deliverAggregate(aggregate)
        }
    }

    private func isRestartingSnapshot() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRestarting
    }

    private func sequenceReuseSnapshot() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sequenceReuseIfHealthy
    }

    private func handleMaxRestarts(role: GatewayRole) {
        let callback = onMaxRestarts
        deliver {
            callback?(role)
        }
    }

    private func computeAggregateLocked() -> AggregateState {
        if isStopping { return .stopped }
        let roles = orderedRoles
        guard !roles.isEmpty else { return .stopped }
        let states = roles.map { roleStates[$0] ?? .stopped }
        if states.allSatisfy({ $0 == .stopped }) {
            return isRestarting ? .restarting : .stopped
        }
        let edgeState = roleStates[.gatewayEdge] ?? .stopped
        let workerStates = [GatewayRole.memoryWorker, GatewayRole.schedulerWorker]
            .compactMap { roleStates[$0] }
        if edgeState == .crashed { return .crashed }
        if edgeState == .running {
            if workerStates.allSatisfy({ $0 == .running }) {
                return isRestarting ? .restarting : .running
            }
            if workerStates.contains(where: { $0 == .crashed || $0 == .stopped }) {
                return .degraded
            }
            return .restarting
        }
        if isRestarting { return .restarting }
        if states.contains(.restarting) { return .restarting }
        if states.contains(.crashed) { return .crashed }
        if hasEverRun { return .restarting }
        return .initializing
    }

    private func recomputeAndNotify() {
        lock.lock()
        let aggregate = computeAggregateLocked()
        let changed = aggregate != lastAggregate
        if changed { lastAggregate = aggregate }
        lock.unlock()
        if changed {
            deliverAggregate(aggregate)
        }
    }

    private func deliverRoleCallback(role: GatewayRole, state: PythonDaemon.State) {
        let callback = onRoleStateChange
        deliver {
            callback?(role, state)
        }
    }

    private func deliverAggregate(_ state: AggregateState) {
        let callback = onStateChange
        deliver {
            callback?(state)
        }
    }

    private func deliver(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }
}
