import XCTest

@testable import utility

final class TextLanguageTests: XCTestCase {
    func testDetectsChineseAndEnglishProse() {
        XCTAssertTrue(TextLanguage.isTargetLanguage("这是一段中文正文，用于测试语言判断。", target: "zh"))
        XCTAssertTrue(TextLanguage.isTargetLanguage("This is an English paragraph for language checks.", target: "en"))
        XCTAssertFalse(TextLanguage.isTargetLanguage("This is an English paragraph for language checks.", target: "zh"))
        XCTAssertFalse(TextLanguage.isTargetLanguage("这是一段中文正文，用于测试语言判断。", target: "en"))
    }

    func testMixedChineseTitleStillCountsAsChinese() {
        let title = "Anthropic 经形式化验证的解析器中的三个缺陷"
        XCTAssertTrue(TextLanguage.isTargetLanguage(title, target: "zh"))
        XCTAssertFalse(TextLanguage.isDifferentLanguage(title, target: "zh"))
    }

    func testJapaneseKanaIsNotTreatedAsChinese() {
        XCTAssertFalse(TextLanguage.isTargetLanguage("これはテストです", target: "zh"))
        XCTAssertTrue(TextLanguage.isTargetLanguage("これはテストです", target: "ja"))
        XCTAssertTrue(TextLanguage.isDifferentLanguage("これはテストです", target: "zh"))
    }

    func testCodeFenceDoesNotOverrideProseLanguage() {
        let markdown = """
            这是中文的说明段落。

            ```swift
            let message = "this code block should be ignored"
            ```
            """
        XCTAssertEqual(TextLanguage.dominantBaseCode(of: markdown), "zh")
    }

    func testEnglishShortTitleDoesNotMatchChineseTarget() {
        XCTAssertFalse(TextLanguage.isTargetLanguage("Building a CLI for coding agents", target: "zh"))
    }

    func testMixedChineseTitleIsNotTreatedAsEnglish() {
        let title = "Anthropic 经形式化验证的解析器中的三个缺陷"
        XCTAssertFalse(TextLanguage.isTargetLanguage(title, target: "en"))
        XCTAssertTrue(TextLanguage.isDifferentLanguage(title, target: "en"))
    }
}

final class RSSDigestTranslationGuardTests: XCTestCase {
    func testPreviewSourceSkipsTextAlreadyInTargetLanguage() {
        let chinese = "这是一段已经使用目标语言写成的正文内容，不需要再次翻译。"
        XCTAssertNil(
            RSSDigestService.previewSourceLanguage(text: chinese, configured: "auto", target: "zh")
        )
        XCTAssertNil(
            RSSDigestService.previewSourceLanguage(text: chinese, configured: "zh", target: "zh")
        )
    }

    func testPreviewSourceResolvesDetectedLanguageForAuto() {
        let english = "This paragraph is written in English and should be translated into Chinese."
        XCTAssertEqual(
            RSSDigestService.previewSourceLanguage(text: english, configured: "auto", target: "zh"),
            "en"
        )
        XCTAssertEqual(
            RSSDigestService.previewSourceLanguage(text: english, configured: "en", target: "zh"),
            "en"
        )
    }

    func testPreviewRejectsTranslationIntoWrongLanguage() {
        let english = "This paragraph is written in English."
        XCTAssertEqual(
            RSSDigestService.preferredTranslation("这段文字已翻译成中文。", original: english, target: "zh"),
            "这段文字已翻译成中文。"
        )
        XCTAssertEqual(
            RSSDigestService.preferredTranslation("This stays in English.", original: "这段文字已是中文。", target: "zh"),
            "这段文字已是中文。"
        )
        XCTAssertEqual(
            RSSDigestService.preferredTranslation("这段是中文。", original: english, target: "en"),
            english
        )
    }

    func testTitleTranslationSkipsTitlesAlreadyInTargetLanguage() {
        XCTAssertFalse(RSSDigestService.needsTitleTranslation("缓存失效的排查方法", target: "zh"))
        XCTAssertTrue(RSSDigestService.needsTitleTranslation("Debugging cache invalidation", target: "zh"))
        XCTAssertTrue(RSSDigestService.needsTitleTranslation("缓存失效的排查方法", target: "en"))
        XCTAssertFalse(RSSDigestService.needsTitleTranslation("Debugging cache invalidation", target: "en"))
    }

    func testAcceptedTitleTranslationDropsSecondLanguageForFirstLanguageTitle() {
        XCTAssertEqual(
            RSSDigestService.acceptedTitleTranslation(
                "Debugging cache invalidation", for: "缓存失效的排查方法", target: "zh"
            ),
            ""
        )
        XCTAssertEqual(
            RSSDigestService.acceptedTitleTranslation(
                "缓存失效的排查方法", for: "Debugging cache invalidation", target: "zh"
            ),
            "缓存失效的排查方法"
        )
        XCTAssertEqual(
            RSSDigestService.acceptedTitleTranslation(
                "Debugging cache invalidation", for: "缓存失效的排查方法", target: "en"
            ),
            "Debugging cache invalidation"
        )
        XCTAssertEqual(
            RSSDigestService.acceptedTitleTranslation(
                "Different English sentence", for: "Debugging cache invalidation", target: "zh"
            ),
            ""
        )
    }
}
