import XCTest

@testable import utility

final class RSSBodyBudgetTests: XCTestCase {
    func testUnderBudgetKeepsNormalizedBody() {
        let text = "First line\r\n\r\nSecond line"
        XCTAssertEqual(RSSBodyBudget.fit(text, limit: 100), "First line\n\nSecond line")
    }

    func testStageOneCompactsWhitespace() {
        let text = "para     one       with        spaces\n\n\n\npara two"
        let fitted = RSSBodyBudget.fit(text, limit: 40)
        XCTAssertLessThanOrEqual(fitted.count, 40)
        XCTAssertTrue(fitted.contains("para one with spaces"))
        XCTAssertFalse(fitted.contains("\n\n\n"))
    }

    func testStageTwoStripsCodeLinksAndImages() {
        let body =
            "Intro paragraph with enough words.\n\n```swift\nlet secret = 1\n```\n\n"
            + "See [the docs](https://example.com/docs) and ![img](https://example.com/a.png).\n\n"
            + "Closing paragraph that repeats words to exceed the budget."
        let fitted = RSSBodyBudget.fit(body, limit: 115)
        XCTAssertLessThanOrEqual(fitted.count, 115)
        XCTAssertFalse(fitted.contains("```"))
        XCTAssertFalse(fitted.contains("https://example.com"))
        XCTAssertTrue(fitted.contains("the docs"))
        XCTAssertTrue(fitted.contains("Intro paragraph"))
    }

    func testStageTwoPreservesComparisonText() {
        let body =
            "Latency < 100ms and > 50ms matters when tuning queues. "
            + String(repeating: "detail ", count: 30)
        let fitted = RSSBodyBudget.fit(body, limit: 160)
        XCTAssertTrue(fitted.contains("Latency < 100ms and > 50ms"))
    }

    func testKeepLinksPreservesMarkdownLinks() {
        let body =
            "Read [the issue](https://example.com/issues/815) carefully. "
            + String(repeating: "detail ", count: 60)
        let fitted = RSSBodyBudget.fit(body, limit: 400, keepLinks: true)
        XCTAssertLessThanOrEqual(fitted.count, 400)
        XCTAssertTrue(fitted.contains("(https://example.com/issues/815)"))
    }

    func testStageThreeKeepsHeadingsAndExcerpts() {
        let section = String(repeating: "details ", count: 80)
        let body = (1...8).map { "# Heading \($0)\n\(section)" }.joined(separator: "\n\n")
        let fitted = RSSBodyBudget.fit(body, limit: 600, headingChars: 30)
        XCTAssertLessThanOrEqual(fitted.count, 600)
        for index in 1...8 {
            XCTAssertTrue(fitted.contains("# Heading \(index)"))
        }
        XCTAssertFalse(fitted.contains(String(repeating: "details ", count: 20)))
    }

    func testStageFourKeepsHeadMiddleTailWithOmission() {
        let body = String(repeating: "alpha beta gamma delta ", count: 120)
        let fitted = RSSBodyBudget.fit(body, limit: 300)
        XCTAssertLessThanOrEqual(fitted.count, 300)
        XCTAssertTrue(fitted.contains("alpha beta"))
        XCTAssertTrue(fitted.contains("省略") || fitted.contains("omitted"))
        XCTAssertTrue(fitted.contains("\n\n"))
    }

    func testExceedsLimit() {
        XCTAssertFalse(RSSBodyBudget.exceedsLimit("abc", limit: 3))
        XCTAssertTrue(RSSBodyBudget.exceedsLimit("abcd", limit: 3))
        XCTAssertFalse(RSSBodyBudget.exceedsLimit("abcd", limit: 0))
    }
}
