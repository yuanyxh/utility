import XCTest

@testable import utility

final class RSSQualitySelectionTests: XCTestCase {
    private func result(
        ok: Bool = true,
        score: Double? = 70,
        reasons: [String]? = nil,
        deduction: String? = nil,
        category: String? = nil,
        types: [String]? = nil
    ) -> QualityScoreResult {
        QualityScoreResult(
            id: "0",
            ok: ok,
            score: score,
            dimensions: nil,
            reasons: reasons,
            deduction: deduction,
            signals: nil,
            category: category,
            types: types,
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

    func testExcludesMediaAndDocumentCategories() {
        XCTAssertEqual(
            RSSQualitySelection.excludedCategory(result(score: 90, category: "media")), "media"
        )
        XCTAssertEqual(
            RSSQualitySelection.excludedCategory(result(score: 90, category: " Document ")),
            "document"
        )
        XCTAssertNil(RSSQualitySelection.excludedCategory(result(score: 90, category: "text")))
        XCTAssertEqual(
            RSSQualitySelection.excludedCategory(result(score: 90, category: "Other")),
            "other"
        )
        XCTAssertNil(
            RSSQualitySelection.excludedCategory(result(ok: false, score: nil, category: "media"))
        )
        XCTAssertNil(RSSQualitySelection.excludedCategory(nil))
    }

    func testDigestHintMatchesWeeklyLikeFeeds() {
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "React Status #487",
                link: "https://react.statuscode.com/issues/487",
                feed: "React Status"
            )
        )
        XCTAssertTrue(
            RSSPreclassifier.isDigest(title: "本周技术周刊", link: "", feed: "周刊")
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "flectar/mail",
                link: "https://github.com/flectar/mail",
                feed: "GitHub Trending Weekly"
            )
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "Building a SQLite engine",
                link: "https://example.com/sqlite",
                feed: "Blog"
            )
        )
    }

    func testFilterTypeAliasesAndMatching() {
        let configured = RSSFilterType.resolveSet([
            "个人叙事", "模型/产品发布", "release_announcement", "Outdated", "unknown",
        ])
        XCTAssertEqual(
            configured,
            [.personalNarrative, .productLaunch, .releaseAnnouncement, .outdated]
        )
        XCTAssertEqual(
            RSSFilterType.matching(
                ["release_announcement", "podcast_episode", "unknown"],
                configured: [.releaseAnnouncement]
            ),
            [.releaseAnnouncement]
        )
        XCTAssertEqual(
            RSSFilterType.resolveSet(["过浅", "shallow"]),
            [.shallow]
        )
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

    func testDeductionTakesPrecedenceOverCreditReasons() {
        let outcome = RSSQualitySelection.outcome(
            result: result(
                score: 10,
                reasons: ["提供了具体发现细节"],
                deduction: "仅为验证流水账"
            ),
            threshold: 60,
            onError: "keep",
            fallbackReason: "fallback"
        )
        XCTAssertEqual(outcome, .filter(reason: "仅为验证流水账"))
    }

    func testHardTypeAppliesConfiguredQualityTypes() {
        let configured = RSSFilterType.resolveSet(["工具展示", "过浅", "发版公告"])
        let repo = result(score: 90, types: ["tool_showcase"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(repo, configured: configured),
            .toolShowcase
        )
        let shallow = result(score: 90, types: ["shallow"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(shallow, configured: configured),
            .shallow
        )
        let release = result(score: 90, types: ["release_announcement"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(release, configured: configured),
            .releaseAnnouncement
        )
        XCTAssertNil(
            RSSQualitySelection.hardType(
                result(ok: false, score: nil, types: ["tool_showcase"]),
                configured: configured
            )
        )
    }

    func testTypeReasonIncludesScoreWhenAvailable() {
        let reason = RSSQualitySelection.typeReason(
            .toolShowcase,
            result: result(score: 70.6)
        )
        XCTAssertTrue(reason.contains("71"))
        XCTAssertEqual(
            RSSQualitySelection.typeReason(.toolShowcase, result: nil),
            RSSFilterType.toolShowcase.label
        )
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
