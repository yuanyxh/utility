import XCTest

@testable import utility

final class RSSQualitySelectionTests: XCTestCase {
    private func result(
        ok: Bool = true,
        score: Double? = 70,
        reasons: [String]? = nil,
        deduction: String? = nil,
        category: String? = nil,
        kind: String? = nil,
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
            kind: kind,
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

    func testHardTypeMatchesConfiguredTexts() {
        let configured = [
            "个人叙事", "模型/产品发布", "release_announcement", "Outdated", "unknown",
        ]
        let matched = result(
            score: 90,
            types: ["release_announcement", "podcast_episode", "UNKNOWN"]
        )
        XCTAssertEqual(
            RSSQualitySelection.hardType(matched, configured: configured),
            "release_announcement"
        )
        let outdated = result(score: 90, types: [" outdated "])
        XCTAssertEqual(
            RSSQualitySelection.hardType(outdated, configured: configured),
            "Outdated"
        )
        let custom = result(score: 90, types: ["个人叙事"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(custom, configured: ["个人叙事", "过浅"]),
            "个人叙事"
        )
        XCTAssertNil(RSSQualitySelection.hardType(matched, configured: []))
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
        let configured = ["工具展示", "过浅", "发版公告"]
        let repo = result(score: 90, types: ["工具展示"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(repo, configured: configured),
            "工具展示"
        )
        let shallow = result(score: 90, types: ["过浅"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(shallow, configured: configured),
            "过浅"
        )
        let release = result(score: 90, types: ["发版公告"])
        XCTAssertEqual(
            RSSQualitySelection.hardType(release, configured: configured),
            "发版公告"
        )
        let unscored = result(ok: false, score: nil, types: ["工具展示"])
        XCTAssertNil(RSSQualitySelection.hardType(unscored, configured: configured))
        let builtinOnly = result(score: 90, types: ["tool_showcase"])
        XCTAssertNil(RSSQualitySelection.hardType(builtinOnly, configured: configured))
    }

    func testSignalReasonMapsStableSignalsInPriorityOrder() {
        let reference = result(score: 0, category: "other", types: nil)
        var withSignals = QualityScoreResult(
            id: reference.id, ok: true, score: 0, dimensions: nil, reasons: nil,
            deduction: nil, signals: ["link_heavy", "reference_like"], category: "other",
            kind: nil, types: nil, engine: "rules", degraded: nil, truncated: nil,
            cached: nil, errorCode: nil, chars: nil, elapsedMs: nil, traceId: nil
        )
        XCTAssertEqual(
            RSSQualitySelection.signalReason(withSignals), L10n.RSS.filterReferenceLike
        )
        withSignals = QualityScoreResult(
            id: reference.id, ok: true, score: 0, dimensions: nil, reasons: nil,
            deduction: nil, signals: ["too_short"], category: nil, kind: nil,
            types: nil, engine: "rules", degraded: nil, truncated: nil, cached: nil,
            errorCode: nil, chars: nil, elapsedMs: nil, traceId: nil
        )
        XCTAssertEqual(RSSQualitySelection.signalReason(withSignals), L10n.RSS.filterTooShort)
        let nonArticle = result(score: 45, types: nil)
        let nonArticleWithSignals = QualityScoreResult(
            id: nonArticle.id, ok: true, score: 45, dimensions: nil, reasons: nil,
            deduction: nil, signals: ["non_article_form", "gate_incomplete"],
            category: "text", kind: nil, types: nil, engine: "llm", degraded: nil,
            truncated: nil, cached: nil, errorCode: nil, chars: nil, elapsedMs: nil,
            traceId: nil
        )
        XCTAssertEqual(
            RSSQualitySelection.signalReason(nonArticleWithSignals),
            L10n.RSS.filterNonArticle
        )
        XCTAssertNil(
            RSSQualitySelection.signalReason(result(ok: false, score: nil, types: nil))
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
