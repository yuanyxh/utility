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

    func testPaywallDetectionIgnoresLongArticleFootnote() {
        let article =
            String(repeating: "Technical paragraph about systems engineering. ", count: 60)
            + "\nAlready a subscriber? Sign in. Subscribe to read more."
        XCTAssertFalse(RSSDigestService.containsPaywall(article))
        XCTAssertTrue(RSSDigestService.containsPaywall("Subscription required. Subscribers only."))
        XCTAssertFalse(
            RSSDigestService.containsPaywall(
                String(repeating: "Discussion of paywalls. ", count: 80)
                    + " This article explains why subscription required banners exist."
            )
        )
    }
}
