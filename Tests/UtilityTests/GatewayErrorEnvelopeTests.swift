import XCTest

@testable import utility

final class GatewayErrorEnvelopeTests: XCTestCase {
    func testExtractsDetailCodeAndLegacyError() {
        XCTAssertEqual(
            GatewayErrorEnvelope.message(from: ["ok": false, "error_code": "invalid_request", "detail": "bad url"]),
            "bad url",
        )
        XCTAssertEqual(
            GatewayErrorEnvelope.message(from: ["ok": false, "error_code": "mesh_disabled"]),
            "mesh_disabled",
        )
        XCTAssertEqual(
            GatewayErrorEnvelope.message(from: ["error": "Hot layer not initialized"]),
            "Hot layer not initialized",
        )
        XCTAssertNil(GatewayErrorEnvelope.message(from: ["ok": true]))
    }

    func testDecodesFromRawData() {
        let data = Data("{\"ok\":false,\"error_code\":\"invalid_request\",\"detail\":\"missing\"}".utf8)
        XCTAssertEqual(GatewayErrorEnvelope.message(from: data), "missing")
        XCTAssertNil(GatewayErrorEnvelope.message(from: Data("not json".utf8)))
    }
}
