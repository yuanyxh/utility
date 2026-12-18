import XCTest

@testable import utility

final class RSSPreclassifierTests: XCTestCase {
    func testDigestClassificationCoversIssueLinksButNotRepos() {
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "Vite finally beats webpack",
                link: "https://javascriptweekly.com/issues/815",
                feed: "JavaScript Weekly"
            )
        )
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "Issue #651",
                link: "https://nodeweekly.com/issues/651",
                feed: "Node Weekly"
            )
        )
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "Some title",
                link: "https://frontendfoc.us/issues/770",
                feed: "Frontend Focus"
            )
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "laravel/rust",
                link: "https://github.com/laravel/rust",
                feed: "GitHub Trending Weekly"
            )
        )
    }

    func testDigestDetectionUsesStructureAndEditionMarkers() {
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "Weekly news",
                link: "https://example.com/posts/1",
                feed: "Blog"
            )
        )
        XCTAssertTrue(
            RSSPreclassifier.isDigest(
                title: "本周技术周刊",
                link: "",
                feed: "周刊"
            )
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "Building a SQLite engine",
                link: "https://example.com/sqlite",
                feed: "Blog"
            )
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "Fix crash on startup",
                link: "https://github.com/org/repo/issues/42",
                feed: "Some Weekly"
            )
        )
        XCTAssertFalse(
            RSSPreclassifier.isDigest(
                title: "Fiber 2.0 is fast",
                link: "https://github.com/org/repo",
                feed: "Some Weekly"
            )
        )
    }

    func testArticleKindHasNoLexicalTypeLabels() {
        let result = RSSPreclassifier.classify(
            title: "Show HN: a tiny CLI",
            link: "https://example.com/show",
            feed: "Blog"
        )
        XCTAssertEqual(result.kind, "article")
    }
}
