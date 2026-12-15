import XCTest

@testable import utility

final class RSSWindowTests: XCTestCase {
    private func item(pubDate: Date, dateKnown: Bool = true) -> RSSItem {
        RSSItem(
            id: "id",
            title: "title",
            link: "https://example.com/post",
            itemDescription: "",
            pubDate: pubDate,
            dateKnown: dateKnown,
            feedName: "feed"
        )
    }

    func testOldKnownDateIsOutsideWindow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = now.addingTimeInterval(-8 * 86400)
        XCTAssertTrue(
            RSSManager.isOutsideDigestWindow(item(pubDate: old), maxAgeDays: 7, now: now)
        )
    }

    func testRecentKnownDateStaysUnread() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recent = now.addingTimeInterval(-7 * 86400 + 1)
        XCTAssertFalse(
            RSSManager.isOutsideDigestWindow(item(pubDate: recent), maxAgeDays: 7, now: now)
        )
    }

    func testUnknownDateIsNeverMarkedRead() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let unknown = item(pubDate: RSSItem.unknownDate, dateKnown: false)
        XCTAssertFalse(
            RSSManager.isOutsideDigestWindow(unknown, maxAgeDays: 7, now: now)
        )
    }

    func testZeroWindowDisablesFiltering() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ancient = now.addingTimeInterval(-3650 * 86400)
        XCTAssertFalse(
            RSSManager.isOutsideDigestWindow(item(pubDate: ancient), maxAgeDays: 0, now: now)
        )
    }
}
