import XCTest

@testable import utility

final class GatewaySocketPathTests: XCTestCase {
    func testShortRootUsesTenantRunDirectory() {
        XCTAssertEqual(
            GatewaySocketPath.derive(
                root: "/tmp/short", tenantID: "local", role: "memory-worker"
            ),
            "/tmp/short/run/memory-worker.sock"
        )
    }

    func testLongRootMatchesPythonFallback() {
        let root = "/tmp/" + String(repeating: "longseg/", count: 15) + "end"
        XCTAssertEqual(
            GatewaySocketPath.derive(
                root: root, tenantID: "local", role: "memory-worker"
            ),
            "/tmp/agent-gateway-\(getuid())/memory-worker-61155e8336c4.sock"
        )
    }

    func testRoleSocketPathUsesSameDerivation() {
        let candidate = AppPaths.configDir.appendingPathComponent(
            "run/memory-worker.sock"
        ).path
        let socketPath = GatewayRole.memoryWorker.socketPath ?? ""
        if candidate.utf8.count <= 100 {
            XCTAssertEqual(socketPath, candidate)
        } else {
            XCTAssertTrue(
                socketPath.hasPrefix("/tmp/agent-gateway-\(getuid())/memory-worker-")
            )
            XCTAssertTrue(socketPath.hasSuffix(".sock"))
        }
        XCTAssertNotEqual(
            socketPath,
            GatewaySocketPath.derive(
                root: AppPaths.configDir.path, tenantID: "local", role: "token-proxy"
            ))
    }
}
