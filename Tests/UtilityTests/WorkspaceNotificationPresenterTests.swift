import XCTest

@testable import utility

@MainActor
final class WorkspaceNotificationPresenterTests: XCTestCase {
    private final class TestClock {
        var date = Date(timeIntervalSince1970: 1_000)
    }

    private func makePresenter(
        clock: TestClock,
    ) -> (WorkspaceNotificationPresenter, () -> [(String, String, String?)]) {
        let presenter = WorkspaceNotificationPresenter(now: { clock.date })
        var published: [(String, String, String?)] = []
        presenter.publish = { title, body, sessionID in
            published.append((title, body, sessionID))
        }
        return (presenter, { published })
    }

    func testSameSessionWithinThreeSecondsIsDeduplicated() {
        let clock = TestClock()
        let (presenter, published) = makePresenter(clock: clock)
        presenter.handle(sessionID: "s1", title: "Done", body: "ok")
        clock.date = clock.date.addingTimeInterval(2.9)
        presenter.handle(sessionID: "s1", title: "Done", body: "ok")
        XCTAssertEqual(published().count, 1)

        clock.date = clock.date.addingTimeInterval(0.2)
        presenter.handle(sessionID: "s1", title: "Done", body: "ok")
        XCTAssertEqual(published().count, 2)
    }

    func testDifferentSessionIsNotDeduplicated() {
        let clock = TestClock()
        let (presenter, published) = makePresenter(clock: clock)
        presenter.handle(sessionID: "s1", title: "A", body: "one")
        clock.date = clock.date.addingTimeInterval(1)
        presenter.handle(sessionID: "s2", title: "B", body: "two")
        XCTAssertEqual(published().map(\.2), ["s1", "s2"])
    }

    func testFocusedSessionIsSuppressedBeforeDedupe() {
        let clock = TestClock()
        let (presenter, published) = makePresenter(clock: clock)
        presenter.isSessionFocused = { $0 == "s1" }
        presenter.handle(sessionID: "s1", title: "Done", body: "ok")
        XCTAssertTrue(published().isEmpty)

        presenter.handle(sessionID: "s2", title: "Done", body: "ok")
        XCTAssertEqual(published().map(\.2), ["s2"])
    }

    func testEmptyTitleAndBodyUseFallbacks() {
        let clock = TestClock()
        let (presenter, published) = makePresenter(clock: clock)
        var requestedTitleFor: String?
        presenter.sessionTitle = { id in
            requestedTitleFor = id
            return "Custom Title"
        }
        presenter.handle(sessionID: "s1", title: "", body: "")
        let item = published().first
        XCTAssertEqual(requestedTitleFor, "s1")
        XCTAssertEqual(item?.0, L10n.Terminal.notifyTitle)
        XCTAssertEqual(item?.1, L10n.Terminal.notifyBody(title: "Custom Title"))
        XCTAssertEqual(item?.2, "s1")
    }

    func testPlainNotifyPublishesWithoutSession() {
        let clock = TestClock()
        let (presenter, published) = makePresenter(clock: clock)
        presenter.notify(title: "Limit", body: "Reached")
        let item = published().first
        XCTAssertEqual(item?.0, "Limit")
        XCTAssertEqual(item?.1, "Reached")
        XCTAssertNil(item?.2)
    }
}
