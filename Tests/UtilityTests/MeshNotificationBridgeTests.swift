import Foundation
import XCTest

@testable import utility

final class MeshNotificationBridgeTests: XCTestCase {
    private var root: URL!
    private var inbox: URL!
    private var trash: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        inbox = root.appendingPathComponent("mesh/inbox/utility-notifier")
        trash = root.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testPollPublishesAndMovesToTrashWithDedup() throws {
        var payloads: [NotificationPayload] = []
        let bridge = MeshNotificationBridge(
            inboxURL: inbox,
            trashURL: trash,
            publish: { payloads.append($0) },
        )
        let body =
            #"{"id":"1","sender":"alert","recipient":"utility-notifier","kind":"notify","payload":{"title":"Low cache rate","body":"50% <= 90%","dedup_key":"cache:local:m1"}}"#
        try body.write(to: inbox.appendingPathComponent("1000-a.json"), atomically: true, encoding: .utf8)
        try body.write(to: inbox.appendingPathComponent("1001-b.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(bridge.pollOnce(), 2)
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(payloads.first?.title, "Low cache rate")
        XCTAssertEqual(payloads.first?.body, "50% <= 90%")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil).count, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).count, 2)
    }

    func testMalformedFileIsMovedToTrashWithoutPublish() throws {
        var payloads: [NotificationPayload] = []
        let bridge = MeshNotificationBridge(
            inboxURL: inbox,
            trashURL: trash,
            publish: { payloads.append($0) },
        )
        try "not json".write(to: inbox.appendingPathComponent("1002-c.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(bridge.pollOnce(), 1)
        XCTAssertTrue(payloads.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).count, 1)
    }
}
