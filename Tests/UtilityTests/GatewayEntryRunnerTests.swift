import XCTest

@testable import utility

final class GatewayEntryRunnerTests: XCTestCase {
    func testParsesLastJSONObjectFromEitherStream() {
        let stdout = "log line\n{\"ok\":true,\"point_count\":3}\n"
        let payload = GatewayEntryRunner.parsePayload(stdout: stdout, stderr: "")
        XCTAssertEqual(payload?["point_count"]?.intValue, 3)

        let stderr = "noise\n{\"ok\":false,\"error_code\":\"snapshot_locked\",\"detail\":\"locked\"}\n"
        let failed = GatewayEntryRunner.parsePayload(stdout: "no json", stderr: stderr)
        let result = GatewayEntryRunResult(
            exitCode: 1, stdout: "", stderr: stderr, payload: failed,
        )
        XCTAssertFalse(result.ok)
        XCTAssertEqual(result.errorCode, "snapshot_locked")
        XCTAssertEqual(result.detail, "locked")
    }

    func testMissingPayloadIsNotOK() {
        let result = GatewayEntryRunResult(
            exitCode: 0, stdout: "", stderr: "", payload: nil,
        )
        XCTAssertTrue(result.ok)
        let failed = GatewayEntryRunResult(
            exitCode: 2, stdout: "", stderr: "", payload: nil,
        )
        XCTAssertFalse(failed.ok)
    }
}
