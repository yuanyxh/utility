import XCTest

@testable import utility

final class RSSDigestRenderTests: XCTestCase {
    private func render(dateKnown: Bool) -> String {
        RSSDigestRender.render(
            day: "2026-11-10",
            articles: [
                RSSDigestRender.Article(
                    title: "Example",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "summary",
                    dateKnown: dateKnown
                )
            ],
            filtered: []
        )
    }

    func testUnknownDateIsMarkedAndRoundTrips() {
        let known = render(dateKnown: true)
        let unknown = render(dateKnown: false)
        XCTAssertNotEqual(known, unknown)

        let parsed = RSSDigestRender.parseArticles(unknown)
        XCTAssertEqual(parsed.first?.title, "Example")
        XCTAssertEqual(parsed.first?.dateKnown, false)
    }

    func testKnownDateHasNoMark() {
        let parsed = RSSDigestRender.parseArticles(render(dateKnown: true))
        XCTAssertEqual(parsed.first?.title, "Example")
        XCTAssertEqual(parsed.first?.dateKnown, true)
    }

    func testNewFormatRendersReasonAndPreview() {
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "How X Works",
                    url: "https://example.com/a",
                    titleTranslation: "How X 的工作原理",
                    summary: "legacy summary",
                    keepReason: "架构清晰，有可复用的设计思路",
                    preview: "正文第一段"
                )
            ],
            filtered: []
        )
        XCTAssertTrue(text.contains("## [How X Works(How X 的工作原理)](https://example.com/a)"))
        XCTAssertTrue(text.contains("> 架构清晰，有可复用的设计思路\n>\n> ---\n>\n> 正文第一段"))
        XCTAssertFalse(text.contains("legacy summary"))
    }

    func testNewFormatRoundTrips() {
        let preview = "## 小节\n\n正文摘录\n\n- 要点"
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "How X Works",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "",
                    keepReason: "保留理由",
                    preview: preview
                )
            ],
            filtered: []
        )
        let parsed = RSSDigestRender.parseArticles(text)
        XCTAssertEqual(parsed.first?.keepReason, "保留理由")
        XCTAssertEqual(parsed.first?.preview, preview)
    }

    func testReasonOnlyRoundTrips() {
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "T",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "",
                    keepReason: "只有保留理由",
                    preview: ""
                )
            ],
            filtered: []
        )
        let parsed = RSSDigestRender.parseArticles(text)
        XCTAssertEqual(parsed.first?.keepReason, "只有保留理由")
        XCTAssertEqual(parsed.first?.preview, "")
    }

    func testLegacySummaryStillRoundTrips() {
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "T",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "旧格式摘要",
                    keepReason: "",
                    preview: ""
                )
            ],
            filtered: []
        )
        let parsed = RSSDigestRender.parseArticles(text)
        XCTAssertEqual(parsed.first?.summary, "旧格式摘要")
        XCTAssertEqual(parsed.first?.keepReason, "")
        XCTAssertEqual(parsed.first?.preview, "")
    }

    func testFilteredTitleTranslationIsRendered() {
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [],
            filtered: [
                RSSDigestRender.Filtered(
                    title: "Release Notes",
                    url: "https://example.com/r",
                    feed: "Feed",
                    reason: "发版公告",
                    titleTranslation: "发布说明"
                )
            ]
        )
        XCTAssertTrue(text.contains("- [Release Notes(发布说明)](https://example.com/r) — [Feed] 发版公告"))
    }

    func testPreviewPreservesLinesAndTruncates() {
        XCTAssertEqual(RSSDigestRender.previewMarkdown("hello\nworld", limit: 7), "hello\nw…")
        XCTAssertEqual(RSSDigestRender.previewMarkdown("a\r\nb", limit: 50), "a\nb")
        XCTAssertEqual(RSSDigestRender.previewMarkdown("abc", limit: 0), "")
    }

    func testPreviewClosesOpenFenceWhenTruncated() {
        let text = "```swift\nlet value = 1\nlet other = 2\nlet third = 3"
        let preview = RSSDigestRender.previewMarkdown(text, limit: 28)
        XCTAssertTrue(preview.contains("```swift"))
        XCTAssertEqual(preview.components(separatedBy: "```").count - 1, 2)
        XCTAssertTrue(preview.hasSuffix("…"))
    }

    func testPreviewClosesFenceOpenerCutAtLimit() {
        let preview = RSSDigestRender.previewMarkdown("abcde\n```python\ncode", limit: 10)
        XCTAssertEqual(preview.components(separatedBy: "```").count - 1, 2)
        XCTAssertTrue(preview.hasSuffix("…"))
    }

    func testPreviewClosesLongFenceWithMatchingLength() {
        let preview = RSSDigestRender.previewMarkdown("````\ncode", limit: 50)
        XCTAssertEqual(preview.components(separatedBy: "````").count - 1, 2)
    }

    func testPreviewDoesNotCloseOnFenceLikeContent() {
        let preview = RSSDigestRender.previewMarkdown("```\n```js\ncode", limit: 50)
        XCTAssertTrue(preview.hasSuffix("```"))
    }

    func testFilteredReasonStaysOnOneLine() {
        let text = RSSDigestRender.render(
            day: "2026-12-09",
            articles: [],
            filtered: [
                RSSDigestRender.Filtered(
                    title: "T",
                    url: "https://example.com/a",
                    feed: "Feed",
                    reason: "第一行\n第二行"
                )
            ]
        )
        XCTAssertTrue(text.contains("— [Feed] 第一行 第二行"))
    }

    func testRSSPromptsUseTargetLanguageVariables() {
        let prompt = RSSPrompt.render(
            "rss_summary",
            [
                "items_text": "entry",
                "source_lang": "auto",
                "target_lang": "zh",
            ]
        )
        XCTAssertNotNil(prompt)
        XCTAssertFalse(prompt?.contains("{source_lang}") ?? true)
        XCTAssertFalse(prompt?.contains("{target_lang}") ?? true)
    }

    func testTranslatePromptHasNoUnresolvedPlaceholders() {
        let prompt = PromptManager.shared.prompt(
            for: "translate",
            variables: ["source": "auto", "target": "zh"]
        )
        XCTAssertFalse(prompt.contains("{source}"))
        XCTAssertFalse(prompt.contains("{target}"))
    }

    func testPreviewKeepsLeadingIndentation() {
        XCTAssertEqual(
            RSSDigestRender.previewMarkdown("    indented code\nnext", limit: 50),
            "    indented code\nnext"
        )
    }

    func testDecorateTitleUsesTranslationForCJKSource() {
        XCTAssertEqual(
            RSSDigestRender.decorateTitle("中文标题", translation: "Chinese Title"),
            "中文标题(Chinese Title)"
        )
    }

    func testTranslatedMarkdownPreviewRoundTrips() {
        let translated = "## 工作原理\n\n这是翻译后的正文。\n\n- 第一点\n- 第二点"
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "How X Works",
                    url: "https://example.com/a",
                    titleTranslation: "X 的工作原理",
                    summary: "",
                    keepReason: "架构清晰",
                    preview: translated
                )
            ],
            filtered: []
        )
        XCTAssertTrue(text.contains("> ## 工作原理\n>\n> 这是翻译后的正文。\n>\n> - 第一点\n> - 第二点"))
        XCTAssertEqual(RSSDigestRender.parseArticles(text).first?.preview, translated)
    }

    func testRawMarkdownPreviewKeepsStructureThroughTranslationShape() {
        let raw = """
            # How X Works

            X has three parts.

            - first part
            - second part

            ```swift
            let value = 1
            ```
            """
        let preview = RSSDigestRender.previewMarkdown(raw, limit: 500)
        XCTAssertTrue(preview.contains("# How X Works"))
        XCTAssertTrue(preview.contains("- first part\n- second part"))
        XCTAssertTrue(preview.contains("```swift\nlet value = 1\n```"))

        let translated =
            preview
            .replacingOccurrences(of: "How X Works", with: "X 的工作原理")
            .replacingOccurrences(of: "X has three parts.", with: "X 分为三部分。")
            .replacingOccurrences(of: "first part", with: "第一部分")
            .replacingOccurrences(of: "second part", with: "第二部分")
        let text = RSSDigestRender.render(
            day: "2026-12-09",
            articles: [
                RSSDigestRender.Article(
                    title: "How X Works",
                    url: "https://example.com/a",
                    titleTranslation: "X 的工作原理",
                    summary: "",
                    keepReason: "结构清晰",
                    preview: translated
                )
            ],
            filtered: []
        )
        XCTAssertTrue(text.contains("> # X 的工作原理"))
        XCTAssertTrue(text.contains("> - 第一部分\n> - 第二部分"))
        XCTAssertEqual(RSSDigestRender.parseArticles(text).first?.preview, translated)
    }

    func testKeepReasonIsLimitedTo50Characters() {
        let long = String(repeating: "字", count: 60)
        let text = RSSDigestRender.render(
            day: "2026-12-08",
            articles: [
                RSSDigestRender.Article(
                    title: "T",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "",
                    keepReason: long,
                    preview: ""
                )
            ],
            filtered: []
        )
        XCTAssertTrue(text.contains("> \(String(repeating: "字", count: 50))\n"))
        XCTAssertFalse(text.contains(long))
    }
}
