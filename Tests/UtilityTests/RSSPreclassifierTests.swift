import XCTest

@testable import utility

final class RSSPreclassifierTests: XCTestCase {
    private func types(
        _ title: String,
        link: String = "https://example.com/post",
        feed: String = "Blog"
    ) -> [RSSFilterType] {
        RSSPreclassifier.filterTypes(title: title, link: link, feed: feed)
    }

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

    func testDeterministicFilterTypes() {
        XCTAssertTrue(types("How I built my own terminal").contains(.personalNarrative))
        XCTAssertTrue(types("By the numbers: Rust adoption").contains(.statisticsOnly))
        XCTAssertTrue(types("Foo v2.1.0 released").contains(.releaseAnnouncement))
        XCTAssertTrue(types("Sponsored: buy our product").contains(.advertisement))
        XCTAssertTrue(types("Show HN: a tiny CLI").contains(.toolShowcase))
        XCTAssertTrue(types("Best editors from 2019").contains(.outdated))
        XCTAssertTrue(types("内容过浅的新闻").contains(.shallow))
        XCTAssertTrue(types("Open letter on model policy").contains(.policyAdvocacy))
        XCTAssertTrue(types("Official statement on model safety").contains(.institutionalStatement))
        XCTAssertTrue(types("Introducing our new model").contains(.productLaunch))
        XCTAssertTrue(
            types(
                "Episode 12: kernels",
                link: "https://buzzsprout.com/123/ep12"
            ).contains(.podcastEpisode)
        )
        XCTAssertTrue(
            types("Security updates roundup for Friday").contains(.securityRoundup)
        )
        XCTAssertTrue(
            types("New dataset released for code benchmarks").contains(.datasetRelease)
        )
        XCTAssertTrue(types("Weekly opinion roundup").contains(.opinionRoundup))
    }

    func testTechnicalArticleMatchesNoType() {
        XCTAssertEqual(
            types(
                "Cancellation support in BPF",
                link: "https://lwn.net/Articles/1112695/",
                feed: "LWN"
            ),
            []
        )
    }

    func testGitHubRepoHomepageIsToolShowcase() {
        XCTAssertTrue(
            types("gofiber/fiber", link: "https://github.com/gofiber/fiber")
                .contains(.toolShowcase)
        )
        XCTAssertTrue(
            types(
                "gofiber/fiber",
                link: "https://github.com/gofiber/fiber/"
            ).contains(.toolShowcase)
        )
        XCTAssertFalse(
            types(
                "Add KDB table engine",
                link: "https://github.com/ClickHouse/ClickHouse/pull/140426"
            ).contains(.toolShowcase)
        )
        XCTAssertFalse(
            types("topics", link: "https://github.com/topics/rust")
                .contains(.toolShowcase)
        )
    }

    func testBroadWordsDoNotTriggerLaunchOrRelease() {
        XCTAssertFalse(types("The open source supply chain problem").contains(.productLaunch))
        XCTAssertFalse(types("Securing open source dependencies").contains(.productLaunch))
        XCTAssertFalse(types("How we automate changelogs").contains(.releaseAnnouncement))
        XCTAssertFalse(types("Building a podcast app").contains(.podcastEpisode))
        XCTAssertTrue(types("Foo v2.1 released").contains(.releaseAnnouncement))
        XCTAssertTrue(types("Security updates for Tuesday").contains(.securityRoundup))
        XCTAssertTrue(types("Open-sourcing our new model weights").contains(.productLaunch))
    }
}
