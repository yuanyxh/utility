import XCTest

@testable import utility

final class RSSDigestServiceFetchTests: XCTestCase {
    private func readResult(_ json: String) throws -> ReadResult {
        try JSONDecoder().decode(ReadResult.self, from: Data(json.utf8))
    }

    func testFallbackSuccessIgnoresEarlierThinAttempt() throws {
        let page = try readResult(
            """
            {"ok":true,"tier":"render","markdown":"full body","warnings":[],
             "attempts":[{"tier":"local","status":"thin"},{"tier":"render","status":"ok"}]}
            """
        )
        let text = String(repeating: "content ", count: 80)
        XCTAssertNil(RSSDigestService.rejection(text, page: page))
    }

    func testThinAttemptStatusIsRejected() throws {
        let page = try readResult(
            """
            {"ok":true,"tier":"local","markdown":"short","warnings":["content is short"],
             "attempts":[{"tier":"local","status":"thin","chars":300}]}
            """
        )
        let text = String(repeating: "short body ", count: 40)
        XCTAssertEqual(RSSDigestService.rejection(text, page: page)?.errorCode, "too_short")
    }

    func testTruncatedAndShortContentAreRejected() throws {
        let truncated = try readResult(#"{"ok":true,"truncated":true,"markdown":"body"}"#)
        XCTAssertEqual(
            RSSDigestService.rejection(String(repeating: "content ", count: 80), page: truncated)?.errorCode,
            "truncated"
        )
        let short = try readResult(#"{"ok":true,"markdown":"tiny"}"#)
        XCTAssertEqual(RSSDigestService.rejection("tiny", page: short)?.errorCode, "too_short")
    }
}
