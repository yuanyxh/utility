import XCTest

@testable import utility

final class RSSQualitySelectionTests: XCTestCase {
    private func result(
        ok: Bool = true,
        score: Double? = 70,
        reasons: [String]? = nil
    ) -> QualityScoreResult {
        QualityScoreResult(
            id: "0",
            ok: ok,
            score: score,
            dimensions: nil,
            reasons: reasons,
            signals: nil,
            engine: nil,
            degraded: nil,
            truncated: nil,
            cached: nil,
            errorCode: nil,
            chars: nil,
            elapsedMs: nil,
            traceId: nil
        )
    }

    func testThresholdBoundaryKeepsEqualScore() {
        let outcome = RSSQualitySelection.outcome(
            result: result(score: 60),
            threshold: 60,
            onError: "keep",
            fallbackReason: "fallback"
        )
        XCTAssertEqual(outcome, .keep)

        let filtered = RSSQualitySelection.outcome(
            result: result(score: 59.9, reasons: ["too shallow"]),
            threshold: 60,
            onError: "keep",
            fallbackReason: "fallback"
        )
        XCTAssertEqual(filtered, .filter(reason: "too shallow"))
    }

    func testMissingResultFollowsOnErrorPolicy() {
        let keep = RSSQualitySelection.outcome(
            result: nil,
            threshold: 60,
            onError: "keep",
            fallbackReason: "fallback"
        )
        XCTAssertEqual(keep, .keep)

        let filter = RSSQualitySelection.outcome(
            result: result(ok: false, score: nil),
            threshold: 60,
            onError: "filter",
            fallbackReason: "score failed"
        )
        XCTAssertEqual(filter, .filter(reason: "score failed"))

        let unknown = RSSQualitySelection.outcome(
            result: nil,
            threshold: 60,
            onError: "Ignore",
            fallbackReason: "score failed"
        )
        XCTAssertEqual(unknown, .keep)
    }

    func testDigestHintMatchesWeeklyLikeFeeds() {
        XCTAssertTrue(RSSQualitySelection.digestHint(title: "React Status #487", feed: "React Status"))
        XCTAssertTrue(RSSQualitySelection.digestHint(title: "本周技术周刊", feed: "周刊"))
        XCTAssertFalse(RSSQualitySelection.digestHint(title: "Building a SQLite engine", feed: "Blog"))
    }

    func testBlankReasonsFallBack() {
        let outcome = RSSQualitySelection.outcome(
            result: result(score: 10, reasons: ["  ", ""]),
            threshold: 60,
            onError: "keep",
            fallbackReason: "fallback"
        )
        XCTAssertEqual(outcome, .filter(reason: "fallback"))
    }

    func testClampsAndChunkRanges() {
        XCTAssertEqual(RSSQualitySelection.clampedThreshold(-5), 0)
        XCTAssertEqual(RSSQualitySelection.clampedThreshold(150), 100)
        XCTAssertEqual(RSSQualitySelection.clampedBatchSize(0), 1)
        XCTAssertEqual(RSSQualitySelection.clampedBatchSize(99), 50)
        XCTAssertEqual(RSSQualitySelection.clampedMaxChars(10), 500)
        XCTAssertEqual(RSSQualitySelection.clampedMaxChars(999999), 60000)
        XCTAssertEqual(RSSQualitySelection.clampedTimeout(1), 10)
        XCTAssertEqual(RSSQualitySelection.clampedTimeout(9999), 600)
        XCTAssertEqual(RSSQualitySelection.clampedMaxItems(-1), 0)
        XCTAssertEqual(RSSQualitySelection.clampedMaxItems(5000), 1000)
        XCTAssertEqual(
            RSSQualitySelection.chunkRanges(count: 45, size: 20),
            [0..<20, 20..<40, 40..<45]
        )
        XCTAssertEqual(RSSQualitySelection.chunkRanges(count: 0, size: 20), [])
    }
}
