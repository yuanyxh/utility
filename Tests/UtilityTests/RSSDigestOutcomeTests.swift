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
}
