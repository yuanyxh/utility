import XCTest

@testable import utility

final class RSSDigestOutcomeTests: XCTestCase {
    private func report(succeeded: Int, failed: Int) -> RSSManager.RSSFetchReport {
        RSSManager.RSSFetchReport(
            inserted: [],
            succeeded: succeeded,
            failedFeeds: (0..<failed).map { "feed-\($0)" },
        )
    }

    func testEveryFeedFailedIsTotalFailure() {
        XCTAssertTrue(report(succeeded: 0, failed: 43).isTotalFailure)
    }

    func testOneFeedSucceededIsNotTotalFailure() {
        XCTAssertFalse(report(succeeded: 1, failed: 42).isTotalFailure)
    }

    func testNoFeedsConfiguredIsNotTotalFailure() {
        XCTAssertFalse(report(succeeded: 0, failed: 0).isTotalFailure)
    }

    func testRenderAnnotatesPartialFailure() {
        let text = RSSDigestRender.render(
            day: "2026-12-06",
            articles: [],
            filtered: [],
            fetchFailure: (43, 43),
        )
        XCTAssertTrue(text.contains("43/43"))
        XCTAssertTrue(text.contains(L10n.RSS.digestEmpty))
    }

    func testRenderWithoutFailureHasNoAnnotation() {
        let text = RSSDigestRender.render(day: "2026-12-06", articles: [], filtered: [])
        XCTAssertFalse(text.contains("43/43"))
        XCTAssertTrue(text.contains(L10n.RSS.digestEmpty))
    }

    func testPartialFailureErrorDescribesCounts() {
        let error = RSSDigestError.partialFetchFailed(
            failed: 2,
            total: 5,
            summary: "rss daily: digest.md articles=3"
        )
        XCTAssertEqual(
            error.errorDescription,
            "(2/5 feeds failed) rss daily: digest.md articles=3"
        )
    }

    func testReadResultDecodesThinAttempt() throws {
        let json = """
            {"ok":true,"url":"https://example.com","markdown":"short","tier":"local",
             "warnings":["content is short"],
             "attempts":[{"tier":"local","status":"thin","chars":12}]}
            """
        let result = try JSONDecoder().decode(ReadResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.tier, "local")
        XCTAssertEqual(result.warnings, ["content is short"])
        XCTAssertEqual(result.attempts?.first?.status, "thin")
        XCTAssertEqual(result.attempts?.first?.chars, 12)
    }

    func testReadResultDecodesFailureKind() throws {
        let json = """
            {"ok":false,"error_code":"all_tiers_failed","failure_kind":"render_timeout",
             "attempts":[{"tier":"render","status":"failed","error_code":"render_timeout"}]}
            """
        let result = try JSONDecoder().decode(ReadResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.errorCode, "all_tiers_failed")
        XCTAssertEqual(result.failureKind, "render_timeout")
        XCTAssertEqual(result.attempts?.first?.errorCode, "render_timeout")
    }
}
