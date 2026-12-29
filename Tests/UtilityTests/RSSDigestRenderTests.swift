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
        XCTAssertTrue(text.contains("> 架构清晰，有可复用的设计思路"))
        XCTAssertTrue(text.contains("```markdown\n正文第一段\n```"))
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

    func testLegacySummaryRendersAsBody() {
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
        XCTAssertEqual(parsed.first?.preview, "旧格式摘要")
        XCTAssertEqual(parsed.first?.keepReason, "")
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
        XCTAssertTrue(
            text.contains(
                "### 发版公告\n\n- [Release Notes(发布说明)](https://example.com/r)"
            ))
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

    func testPreviewDropsTruncatedMarkdownLinkTarget() {
        let text = "Check [guide](https://example.com/path)"
        XCTAssertEqual(RSSDigestRender.previewMarkdown(text, limit: 30), "Check guide…")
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
        XCTAssertTrue(text.contains("### 第一行 第二行"))
    }

    func testFilteredGroupsByReasonKeepingFirstSeenOrder() {
        let entries = [
            ("A", "工具展示"), ("B", "发版公告"), ("C", "工具展示"), ("D", "广告"),
            ("E", "发版公告"),
        ].map { title, reason in
            RSSDigestRender.Filtered(
                title: title,
                url: "https://example.com/\(title)",
                feed: "Feed",
                reason: reason
            )
        }
        let text = RSSDigestRender.render(day: "2026-12-17", articles: [], filtered: entries)
        let expected = """
            ## 已过滤条目

            ### 工具展示

            - [A](https://example.com/A)
            - [C](https://example.com/C)

            ### 发版公告

            - [B](https://example.com/B)
            - [E](https://example.com/E)

            ### 广告

            - [D](https://example.com/D)
            """
        XCTAssertTrue(text.contains(expected))
        let parsed = RSSDigestRender.parseFiltered(text)
        XCTAssertEqual(parsed.map(\.title), ["A", "C", "B", "E", "D"])
        XCTAssertEqual(parsed.map(\.reason), ["工具展示", "工具展示", "发版公告", "发版公告", "广告"])
    }

    func testLegacyInlineFilteredReasonStillParses() {
        let text = """
            ## 已过滤条目

            - [Old](https://example.com/old)
              > 发版公告
            """
        let parsed = RSSDigestRender.parseFiltered(text)
        XCTAssertEqual(parsed.first?.title, "Old")
        XCTAssertEqual(parsed.first?.reason, "发版公告")
    }

    func testRSSPromptsUseTargetLanguageVariables() {
        let prompt = PromptManager.shared.prompt(
            for: "rss_summary",
            variables: [
                "items_text": "entry",
                "source_lang": "auto",
                "target_lang": "zh",
            ]
        )
        XCTAssertFalse(prompt.isEmpty)
        XCTAssertFalse(prompt.contains("{source_lang}"))
        XCTAssertFalse(prompt.contains("{target_lang}"))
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
        XCTAssertTrue(
            text.contains("```markdown\n## 工作原理\n\n这是翻译后的正文。\n\n- 第一点\n- 第二点\n```")
        )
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
        XCTAssertTrue(text.contains("# X 的工作原理"))
        XCTAssertTrue(text.contains("- 第一部分\n- 第二部分"))
        XCTAssertEqual(RSSDigestRender.parseArticles(text).first?.preview, translated)
    }

    func testFailedSectionRendersAndRoundTrips() {
        let text = RSSDigestRender.render(
            day: "2026-12-11",
            articles: [],
            filtered: [],
            failed: [
                RSSDigestRender.Failed(
                    title: "Dead Link",
                    url: "https://example.com/dead",
                    titleTranslation: "失效链接",
                    failure: "链接失效"
                )
            ]
        )
        XCTAssertTrue(text.contains("## 失败条目"))
        XCTAssertTrue(
            text.contains("- [Dead Link(失效链接)](https://example.com/dead)\n  > 链接失效")
        )
        let parsed = RSSDigestRender.parseFailed(text)
        XCTAssertEqual(parsed.first?.title, "Dead Link(失效链接)")
        XCTAssertEqual(parsed.first?.url, "https://example.com/dead")
        XCTAssertEqual(parsed.first?.failure, "链接失效")
    }

    func testFilteredSectionRoundTripsNewFormat() {
        let text = RSSDigestRender.render(
            day: "2026-12-11",
            articles: [],
            filtered: [
                RSSDigestRender.Filtered(
                    title: "Release Notes",
                    url: "https://example.com/r",
                    feed: "Feed",
                    reason: "发版公告"
                )
            ]
        )
        let parsed = RSSDigestRender.parseFiltered(text)
        XCTAssertEqual(parsed.first?.title, "Release Notes")
        XCTAssertEqual(parsed.first?.url, "https://example.com/r")
        XCTAssertEqual(parsed.first?.reason, "发版公告")
    }

    func testPreviewFenceOutgrowsEmbeddedFences() {
        let preview = "```swift\nlet value = 1\n```"
        let text = RSSDigestRender.render(
            day: "2026-12-11",
            articles: [
                RSSDigestRender.Article(
                    title: "T",
                    url: "https://example.com/a",
                    titleTranslation: "",
                    summary: "",
                    keepReason: "理由",
                    preview: preview
                )
            ],
            filtered: []
        )
        XCTAssertTrue(text.contains("````markdown\n```swift\nlet value = 1\n```\n````"))
        XCTAssertEqual(RSSDigestRender.parseArticles(text).first?.preview, preview)
    }

    func testKeepReasonIsRenderedInFull() {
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
        XCTAssertTrue(text.contains("> \(long)\n"))
    }

    func testNormalizeURLOnlyTrimsPathTrailingSlash() {
        XCTAssertEqual(RSSDigestRender.normalizeURL("https://example.com/a/"), "https://example.com/a")
        XCTAssertEqual(
            RSSDigestRender.normalizeURL("https://example.com/search?q=foo/"),
            "https://example.com/search?q=foo/",
        )
        XCTAssertEqual(RSSDigestRender.normalizeURL("https://example.com/?a=1#x"), "https://example.com?a=1")
        XCTAssertEqual(
            RSSDigestRender.normalizeURL("https://GitHub.com/Example-Org/Repo"),
            "https://github.com/Example-Org/Repo",
        )
        XCTAssertEqual(
            RSSDigestRender.normalizeURL("https://example.com/ABC?Token=AbC"),
            "https://example.com/ABC?Token=AbC",
        )
    }
}
