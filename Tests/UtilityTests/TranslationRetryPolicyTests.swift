import XCTest

@testable import utility

final class TranslationRetryPolicyTests: XCTestCase {
    func testEmptyOutputRetries() {
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "你好", output: ""))
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "你好", output: "  \n"))
    }

    func testUnchangedTranslatableInputRetries() {
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "完成", output: "完成"))
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "好的", output: "好的"))
        XCTAssertTrue(
            TranslationRetryPolicy.shouldRetry(
                input: "The quick brown fox.", output: "The quick brown fox.",
            ),
        )
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "Hello", output: "Hello"))
    }

    func testWhitespaceOnlyDifferenceRetries() {
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "hello\nworld", output: "hello world"))
    }

    func testEmptyOutputDoesNotRetryPreservableInput() {
        XCTAssertFalse(
            TranslationRetryPolicy.shouldRetry(input: "https://example.com/a?b=1", output: ""),
        )
        XCTAssertFalse(
            TranslationRetryPolicy.shouldRetry(input: "function foo() { return 42; }", output: ""),
        )
        XCTAssertFalse(
            TranslationRetryPolicy.shouldRetry(input: "{\"name\": \"test\"}", output: ""),
        )
    }

    func testParenthesizedSentenceAndUppercaseWordRetry() {
        XCTAssertTrue(
            TranslationRetryPolicy.shouldRetry(input: "Hello (world)", output: "Hello (world)"),
        )
        XCTAssertTrue(
            TranslationRetryPolicy.shouldRetry(
                input: "See [1] for details", output: "See [1] for details",
            ),
        )
        XCTAssertTrue(TranslationRetryPolicy.shouldRetry(input: "SUCCESS", output: "SUCCESS"))
    }

    func testTranslatedOutputDoesNotRetry() {
        XCTAssertFalse(TranslationRetryPolicy.shouldRetry(input: "你好", output: "Hello"))
    }

    func testSentenceWithSlashOrComparisonStillRetries() {
        XCTAssertTrue(
            TranslationRetryPolicy.shouldRetry(
                input: "Use /goal to set an objective",
                output: "Use /goal to set an objective",
            )
        )
        XCTAssertTrue(
            TranslationRetryPolicy.shouldRetry(
                input: "1 < x and y > 2",
                output: "1 < x and y > 2",
            )
        )
    }

    func testPreservableInputsDoNotRetry() {
        let inputs = [
            "function foo() { return 42; }",
            "{\"name\": \"test\"}",
            "https://example.com/a?b=1",
            "GET /api/v1/users?page=1",
            "2026-12-04 09:13:00",
        ]
        for input in inputs {
            XCTAssertFalse(TranslationRetryPolicy.shouldRetry(input: input, output: input), input)
        }
    }

    func testFallbackTargetFollowsChineseSide() {
        XCTAssertEqual(
            TranslationRetryPolicy.fallbackTarget(for: "好的", firstLang: "zh", secondLang: "en"),
            "en",
        )
        XCTAssertEqual(
            TranslationRetryPolicy.fallbackTarget(for: "Hello", firstLang: "zh", secondLang: "en"),
            "zh",
        )
        XCTAssertEqual(
            TranslationRetryPolicy.fallbackTarget(for: "好的", firstLang: "en", secondLang: "zh"),
            "en",
        )
        XCTAssertEqual(
            TranslationRetryPolicy.fallbackTarget(for: "Hello", firstLang: "en", secondLang: "zh"),
            "zh",
        )
    }

    func testKanaFallsBackToChinese() {
        XCTAssertEqual(
            TranslationRetryPolicy.fallbackTarget(
                for: "これはテストです", firstLang: "zh", secondLang: "en",
            ),
            "zh",
        )
    }
}
