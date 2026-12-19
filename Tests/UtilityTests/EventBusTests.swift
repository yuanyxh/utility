import XCTest

@testable import utility

final class EventBusTests: XCTestCase {
    private struct Payload: Equatable {
        let value: String
    }

    private enum TestEvent {
        static let changed = EventKey<Payload>("test.changed")
        static let ready = EventKey<Void>("test.ready")
    }

    func testTypedPayloadIsDelivered() {
        var received: Payload?
        let token = EventBus.shared.subscribe(TestEvent.changed) { received = $0 }
        EventBus.shared.publish(TestEvent.changed, payload: Payload(value: "ok"))
        EventBus.shared.unsubscribe(TestEvent.changed, id: token)
        EventBus.shared.publish(TestEvent.changed, payload: Payload(value: "ignored"))
        XCTAssertEqual(received, Payload(value: "ok"))
    }

    func testVoidEventDeliversWithoutPayload() {
        var count = 0
        let token = EventBus.shared.subscribe(TestEvent.ready) { count += 1 }
        EventBus.shared.publish(TestEvent.ready)
        EventBus.shared.unsubscribe(TestEvent.ready, id: token)
        EventBus.shared.publish(TestEvent.ready)
        XCTAssertEqual(count, 1)
    }
}
