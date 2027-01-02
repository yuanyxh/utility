import XCTest

@testable import utility

private final class FakeGatewayDaemon: PythonDaemonControlling {
    var state: PythonDaemon.State = .stopped
    var onStateChange: ((PythonDaemon.State) -> Void)?
    var onMaxRestarts: ((Int) -> Void)?
    var starts: [Bool] = []
    var stopCount = 0
    var stopAndWaitCount = 0
    var forceRestartCount = 0
    var onStopAndWait: (() -> Void)?

    func start(reuseIfHealthy: Bool) {
        starts.append(reuseIfHealthy)
    }

    func stop() {
        stopCount += 1
    }

    func stopAndWait(timeout: TimeInterval) {
        stopAndWaitCount += 1
        onStopAndWait?()
    }

    func forceRestart() {
        forceRestartCount += 1
    }

    func emit(_ next: PythonDaemon.State) {
        state = next
        onStateChange?(next)
    }

    func emitMaxRestarts() {
        onMaxRestarts?(3)
    }
}

final class GatewayProcessSupervisorTests: XCTestCase {
    private func makeConfig(role: GatewayRole) -> PythonDaemon.Config {
        PythonDaemon.Config.make(
            entry: role.entry,
            service: role.expectedService,
            readySignals: role.readySignals,
            environment: { [:] },
            logTag: role.rawValue
        )
    }

    private func makeSupervisor() -> (GatewayProcessSupervisor, [GatewayRole: FakeGatewayDaemon]) {
        var fakes: [GatewayRole: FakeGatewayDaemon] = [:]
        let configs: [GatewayRole: () -> PythonDaemon.Config] = [
            .memoryWorker: { [self] in makeConfig(role: .memoryWorker) },
            .schedulerWorker: { [self] in makeConfig(role: .schedulerWorker) },
            .gatewayEdge: { [self] in makeConfig(role: .gatewayEdge) },
        ]
        let supervisor = GatewayProcessSupervisor(
            configuration: .init(
                configs: configs,
                factory: { config in
                    let fake = FakeGatewayDaemon()
                    fakes[GatewayRole(rawValue: config.logTag) ?? .memoryWorker] = fake
                    return fake
                })
        )
        return (supervisor, fakes)
    }

    func testStartupOrderIsMemoryThenSchedulerThenEdge() {
        let (supervisor, fakes) = makeSupervisor()
        supervisor.start(reuseIfHealthy: true)
        let memory = fakes[.memoryWorker]!
        let scheduler = fakes[.schedulerWorker]!
        let edge = fakes[.gatewayEdge]!

        XCTAssertEqual(memory.starts, [true])
        XCTAssertTrue(scheduler.starts.isEmpty)
        XCTAssertTrue(edge.starts.isEmpty)
        XCTAssertEqual(supervisor.aggregateState, .initializing)

        memory.emit(.starting)
        memory.emit(.running)
        XCTAssertEqual(scheduler.starts, [true])
        XCTAssertTrue(edge.starts.isEmpty)

        scheduler.emit(.starting)
        scheduler.emit(.running)
        XCTAssertEqual(edge.starts, [true])
        XCTAssertEqual(supervisor.aggregateState, .initializing)

        edge.emit(.starting)
        edge.emit(.running)
        XCTAssertEqual(supervisor.aggregateState, .running)
    }

    func testCrashStatesAreIndependentAndAggregated() {
        let (supervisor, fakes) = makeSupervisor()
        supervisor.start(reuseIfHealthy: false)
        let memory = fakes[.memoryWorker]!
        let scheduler = fakes[.schedulerWorker]!
        let edge = fakes[.gatewayEdge]!
        memory.emit(.starting)
        memory.emit(.running)
        scheduler.emit(.starting)
        scheduler.emit(.running)
        edge.emit(.starting)
        edge.emit(.running)
        XCTAssertEqual(supervisor.aggregateState, .running)

        memory.emit(.restarting)
        XCTAssertEqual(supervisor.aggregateState, .restarting)
        memory.emit(.crashed)
        XCTAssertEqual(supervisor.aggregateState, .degraded)
        XCTAssertEqual(scheduler.state, .running)
        XCTAssertEqual(edge.state, .running)

        edge.emit(.crashed)
        XCTAssertEqual(supervisor.aggregateState, .crashed)
    }

    func testMaxRestartsCallbackIsForwardedPerRole() {
        let (supervisor, fakes) = makeSupervisor()
        var roles: [GatewayRole] = []
        supervisor.onMaxRestarts = { roles.append($0) }
        supervisor.start(reuseIfHealthy: false)
        fakes[.memoryWorker]!.emit(.starting)
        fakes[.memoryWorker]!.emitMaxRestarts()
        fakes[.memoryWorker]!.emit(.crashed)
        fakes[.schedulerWorker]!.emitMaxRestarts()
        XCTAssertEqual(roles, [.memoryWorker, .schedulerWorker])
    }

    func testStopAndWaitStopsEveryRole() {
        let (supervisor, fakes) = makeSupervisor()
        supervisor.start(reuseIfHealthy: false)
        supervisor.stopAndWait(timeout: 1.0)
        for role in GatewayRole.startupOrder {
            XCTAssertEqual(fakes[role]!.stopAndWaitCount, 1)
        }
        XCTAssertEqual(supervisor.aggregateState, .stopped)
    }

    func testForceRestartStopsAllThenRestartsInOrder() {
        let (supervisor, fakes) = makeSupervisor()
        let memory = fakes[.memoryWorker]!
        let scheduler = fakes[.schedulerWorker]!
        let edge = fakes[.gatewayEdge]!
        supervisor.start(reuseIfHealthy: false)
        memory.emit(.starting)
        memory.emit(.running)
        scheduler.emit(.starting)
        scheduler.emit(.running)
        edge.emit(.starting)
        edge.emit(.running)
        XCTAssertEqual(supervisor.aggregateState, .running)

        let stopped = expectation(description: "all stopped")
        var remaining = 3
        for role in GatewayRole.startupOrder {
            fakes[role]!.onStopAndWait = {
                remaining -= 1
                if remaining == 0 { stopped.fulfill() }
            }
        }
        supervisor.forceRestart()
        wait(for: [stopped], timeout: 2.0)
        let restarted = expectation(description: "restart sequence begins")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { restarted.fulfill() }
        wait(for: [restarted], timeout: 1.0)

        XCTAssertEqual(supervisor.aggregateState, .restarting)
        XCTAssertEqual(memory.forceRestartCount, 1)
        XCTAssertEqual(scheduler.forceRestartCount, 0)
        XCTAssertEqual(edge.forceRestartCount, 0)

        memory.emit(.starting)
        memory.emit(.running)
        XCTAssertEqual(scheduler.forceRestartCount, 1)
        scheduler.emit(.starting)
        scheduler.emit(.running)
        XCTAssertEqual(edge.forceRestartCount, 1)
        edge.emit(.starting)
        edge.emit(.running)
        XCTAssertEqual(supervisor.aggregateState, .running)
        XCTAssertEqual(memory.stopAndWaitCount, 1)
        XCTAssertEqual(scheduler.stopAndWaitCount, 1)
        XCTAssertEqual(edge.stopAndWaitCount, 1)
    }

    func testHealthyBodyRejectsNotReadyAndServiceMismatch() {
        let ready = Data(
            "{\"status\":\"ok\",\"service\":\"memory-worker\",\"ready\":true}".utf8
        )
        let notReady = Data(
            "{\"status\":\"ok\",\"service\":\"memory-worker\",\"ready\":false}".utf8
        )
        XCTAssertTrue(isHealthyBody(ready, service: "memory-worker"))
        XCTAssertFalse(isHealthyBody(notReady, service: "memory-worker"))
        XCTAssertFalse(isHealthyBody(ready, service: "scheduler-worker"))
    }

    func testHealthyBodyAcceptsProxyStatusOnlyContract() {
        let proxyHealth = Data("{\"status\":\"ok\"}".utf8)
        XCTAssertTrue(isHealthyBody(proxyHealth, service: nil))
        XCTAssertFalse(isHealthyBody(Data("{\"status\":\"degraded\"}".utf8), service: nil))
        XCTAssertFalse(
            isHealthyBody(Data("{\"status\":\"ok\",\"ready\":false}".utf8), service: nil)
        )
    }

    func testHealthyBodyAcceptsDegradedEdgeService() {
        let service = GatewayRuntimeContract.gatewayEdgeExpectedService
        let degraded = Data(
            "{\"status\":\"degraded\",\"service\":\"\(service)\",\"ready\":true}".utf8
        )
        let otherService = Data(
            "{\"status\":\"degraded\",\"service\":\"memory-worker\",\"ready\":true}".utf8
        )
        XCTAssertTrue(isHealthyBody(degraded, service: service))
        XCTAssertFalse(isHealthyBody(otherService, service: service))
        XCTAssertFalse(isHealthyBody(degraded, service: "memory-worker"))
    }

    func testHealthWatchStartupFailureAndSteadyThreshold() {
        let startup = HealthWatch(steady: false, startupLimit: 2)
        XCTAssertFalse(startup.recordFailure())
        XCTAssertFalse(startup.recordFailure())
        XCTAssertTrue(startup.recordFailure())
        XCTAssertTrue(startup.markHealthy())
        XCTAssertFalse(startup.markHealthy())

        let steady = HealthWatch(steady: true, startupLimit: 5)
        XCTAssertFalse(steady.markHealthy())
        XCTAssertFalse(steady.recordFailure())
        XCTAssertFalse(steady.recordFailure())
        XCTAssertFalse(steady.recordFailure())
        XCTAssertFalse(steady.recordFailure())
        XCTAssertTrue(steady.recordFailure())
        XCTAssertFalse(steady.markHealthy())
        XCTAssertFalse(steady.recordFailure())
    }

    func testLockedFlagSetIsVisibleAcrossThreads() {
        let flag = LockedFlag()
        XCTAssertFalse(flag.get())
        let done = expectation(description: "set")
        DispatchQueue.global().async {
            flag.set()
            done.fulfill()
        }
        wait(for: [done], timeout: 1.0)
        XCTAssertTrue(flag.get())
    }

    func testUDSHealthProbeRoundTrip() throws {
        let directory = URL(
            fileURLWithPath: "/tmp/uds-\(UUID().uuidString.prefix(8))",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: directory, resultingItemURL: nil) }
        let socketPath = directory.appendingPathComponent("health.sock").path
        let server = try UDSStubServer(socketPath: socketPath, service: "memory-worker")
        defer { server.close() }
        let probe = UDSPythonHealthProbe(
            socketPath: { socketPath },
            tenant: { .local(root: directory.path) },
            timeout: 2.0
        )
        XCTAssertTrue(probe.checkSync(service: "memory-worker"))
        XCTAssertFalse(probe.checkSync(service: "scheduler-worker"))
        XCTAssertEqual(server.lastMethod, "health")
        XCTAssertEqual(server.lastTenantID, GatewayRuntimeContract.defaultTenantID)
        XCTAssertEqual(server.lastPrincipalTenantID, GatewayRuntimeContract.defaultTenantID)
        XCTAssertEqual(server.lastPrincipalUserID, NSUserName())
        XCTAssertEqual(server.lastActiveScopeID, server.lastScopeID)
        XCTAssertEqual(server.lastScopeUserID, NSUserName())
        XCTAssertTrue(server.lastReadableScopes.contains(server.lastActiveScopeID))
        XCTAssertTrue(
            server.lastReadableScopes.contains(
                UnixSocketIPC.Tenant.tenantScopeID(GatewayRuntimeContract.defaultTenantID)
            )
        )
    }

    func testScheduleRestartStopsAfterMaxRestarts() {
        let config = PythonDaemon.Config(
            entry: "test",
            arguments: { [] },
            endpoint: .injectable(StubHealthProbe(healthy: false)),
            service: nil,
            maxRestarts: 1,
            environment: { [:] },
            logTag: "TestDaemon"
        )
        let daemon = PythonDaemon(config: config)
        let reached = expectation(description: "max restarts reported")
        let lock = NSLock()
        var reports = 0
        daemon.onMaxRestarts = { _ in
            lock.lock()
            reports += 1
            lock.unlock()
            reached.fulfill()
        }
        daemon.scheduleRestart()
        wait(for: [reached], timeout: 1.0)
        daemon.scheduleRestart()
        daemon.scheduleRestart()
        let settle = expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { settle.fulfill() }
        wait(for: [settle], timeout: 1.0)
        lock.lock()
        let count = reports
        lock.unlock()
        XCTAssertEqual(count, 1)
        XCTAssertEqual(daemon.state, .crashed)
    }

    func testUnixSocketTenantScopeDerivationMatchesGatewayRules() {
        let local = UnixSocketIPC.Tenant(tenantID: "local", userID: "alice", root: "/tmp")
        XCTAssertEqual(local.personalScopeID, "personal:alice")
        XCTAssertEqual(local.readableScopeIDs, ["tenant:local", "personal:alice"])

        let tenant = UnixSocketIPC.Tenant(tenantID: "acme", userID: "alice", root: "/tmp")
        XCTAssertEqual(tenant.personalScopeID, "personal:acme:alice")
        XCTAssertEqual(
            tenant.readableScopeIDs,
            ["tenant:acme", "tenant_public:acme", "personal:acme:alice"]
        )

        let unsafe = UnixSocketIPC.Tenant(tenantID: "acme", userID: "a b", root: "/tmp")
        XCTAssertEqual(unsafe.personalScopeID, "personal:acme:a_b-7dbde935")
    }

    func testReadySignalKeepsDrainingStderrAfterReady() throws {
        let marker = URL(fileURLWithPath: "/tmp/edge-drain-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.trashItem(at: marker, resultingItemURL: nil) }
        let script = """
            printf 'READY\\n' >&2
            dd if=/dev/zero bs=1024 count=512 2>/dev/null | tr '\\0' 'x' >&2
            touch '\(marker.path)'
            sleep 5
            """
        let config = PythonDaemon.Config(
            entry: "test",
            executablePath: "/bin/sh",
            arguments: { ["-c", script] },
            endpoint: .injectable(StubHealthProbe(healthy: true)),
            service: nil,
            readySignals: ["READY"],
            environment: { [:] },
            logTag: "DrainDaemon"
        )
        let daemon = PythonDaemon(config: config)
        defer { daemon.stopAndWait(timeout: 2.0) }
        let running = expectation(description: "daemon running")
        daemon.onStateChange = { state in
            if state == .running { running.fulfill() }
        }
        daemon.start(reuseIfHealthy: false)
        wait(for: [running], timeout: 4.0)
        XCTAssertEqual(daemon.state, .running)
        let deadline = Date().addingTimeInterval(3.0)
        while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
    }
}

private final class UDSStubServer {
    private let fd: Int32
    private let queue = DispatchQueue(label: "uds-stub")
    private let done = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var method = ""
    private var tenantID = ""
    private var payload: ConfigValue?
    private let service: String

    init(socketPath: String, service: String) throws {
        self.service = service
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "uds", code: 1) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(socketPath.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw NSError(domain: "uds", code: 2)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            destination.copyBytes(from: bytes)
            destination[bytes.count] = 0
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 2) == 0 else {
            throw NSError(domain: "uds", code: 3)
        }
        queue.async { [weak self] in self?.serve() }
    }

    var lastMethod: String {
        lock.lock()
        defer { lock.unlock() }
        return method
    }

    var lastTenantID: String {
        lock.lock()
        defer { lock.unlock() }
        return tenantID
    }

    var lastPrincipalTenantID: String {
        lock.lock()
        defer { lock.unlock() }
        return payload?["principal"]?["tenant_id"]?.stringValue ?? ""
    }

    var lastPrincipalUserID: String {
        lock.lock()
        defer { lock.unlock() }
        return payload?["principal"]?["user_id"]?.stringValue ?? ""
    }

    var lastActiveScopeID: String {
        lock.lock()
        defer { lock.unlock() }
        return payload?["principal"]?["active_scope_id"]?.stringValue ?? ""
    }

    var lastReadableScopes: [String] {
        lock.lock()
        defer { lock.unlock() }
        return payload?["principal"]?["readable_scope_ids"]?.arrayValue?
            .compactMap(\.stringValue) ?? []
    }

    var lastScopeID: String {
        lock.lock()
        defer { lock.unlock() }
        return payload?["scope"]?["scope_id"]?.stringValue ?? ""
    }

    var lastScopeUserID: String {
        lock.lock()
        defer { lock.unlock() }
        return payload?["scope"]?["user_id"]?.stringValue ?? ""
    }

    func close() {
        shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
        _ = done.wait(timeout: .now() + 0.5)
    }

    private func serve() {
        defer { done.signal() }
        var served = 0
        while served < 2 {
            let client = accept(fd, nil, nil)
            if client < 0 { return }
            handle(client)
            served += 1
        }
    }

    private func handle(_ client: Int32) {
        defer { Darwin.close(client) }
        guard let header = readExact(client, 4) else { return }
        let length = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).byteSwapped }
        guard length > 0, length <= 1_000_000,
            let body = readExact(client, Int(length)),
            let request = try? ConfigValue.loadJSON(body)
        else { return }
        lock.lock()
        method = request["method"]?.stringValue ?? ""
        tenantID = request["tenant"]?["tenant_id"]?.stringValue ?? ""
        payload = request["tenant"]
        lock.unlock()
        let ok = method == "health"
        let result: ConfigValue =
            ok
            ? .object([
                "status": .string("ok"),
                "service": .string(service),
                "ready": .bool(true),
            ])
            : .null
        let frame: ConfigValue =
            ok
            ? .object(["type": .string("response"), "result": result])
            : .object(["type": .string("error"), "error": .object(["code": .string("ipc_protocol_error")])])
        guard let data = try? frame.jsonData(pretty: false, sortedKeys: true) else { return }
        writeExact(client, withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data)
    }

    private func readExact(_ fd: Int32, _ count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let n = buffer.withUnsafeMutableBytes { raw in
                recv(fd, raw.baseAddress!.advanced(by: offset), count - offset, 0)
            }
            if n <= 0 { return nil }
            offset += n
        }
        return Data(buffer)
    }

    private func writeExact(_ fd: Int32, _ data: Data) {
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            let n = bytes.withUnsafeBytes { raw in
                send(fd, raw.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            }
            if n <= 0 { return }
            offset += n
        }
    }
}

private struct StubHealthProbe: PythonHealthProbe {
    let healthy: Bool

    func checkSync(service: String?) -> Bool { healthy }
    func checkAsync(service: String?) async -> Bool { healthy }
}
