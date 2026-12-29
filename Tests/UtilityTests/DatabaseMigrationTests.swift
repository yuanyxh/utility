import GRDB
import XCTest

@testable import utility

final class DatabaseMigrationTests: XCTestCase {
    private func migrateAndSeed() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        let migrator = AppDatabase.makeMigrator()
        try migrator.migrate(queue, upTo: "v5")
        try queue.write { db in
            let sql = """
                INSERT INTO rss_item
                    (id, title, link, item_description, pub_date, feed_name, is_read, date_known, created_at)
                VALUES (?, ?, ?, '', '2026-12-01 00:00:00', ?, ?, 1, ?)
                """
            try db.execute(
                sql: sql,
                arguments: ["read", "Old", "https://Example.com/a/", "Feed", true, Date(timeIntervalSince1970: 10)]
            )
            try db.execute(
                sql: sql,
                arguments: ["unread", "New", "https://example.com/a", "Feed", false, Date(timeIntervalSince1970: 20)]
            )
            try db.execute(
                sql: sql,
                arguments: [
                    "pathcase", "PathCase", "https://example.com/A", "Feed", false, Date(timeIntervalSince1970: 30),
                ]
            )
            try db.execute(
                sql: sql,
                arguments: ["unknown", "Unknown", "https://example.com/other", "Feed", false, nil]
            )
        }
        try migrator.migrate(queue)
        return queue
    }

    func testV6KeepsUnreadHostVariantAndPathCaseRemovesDuplicate() throws {
        let queue = try migrateAndSeed()
        let ids = try queue.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM rss_item ORDER BY id")
        }
        XCTAssertEqual(ids, ["pathcase", "unknown", "unread"])
    }

    func testV6KeepsOneReadDuplicateAndIgnoresEmptyLinks() throws {
        let queue = try DatabaseQueue()
        let migrator = AppDatabase.makeMigrator()
        try migrator.migrate(queue, upTo: "v5")
        try queue.write { db in
            let sql = """
                INSERT INTO rss_item
                    (id, title, link, item_description, pub_date, feed_name, is_read, date_known, created_at)
                VALUES (?, ?, ?, '', '2026-12-01 00:00:00', 'Feed', ?, 1, ?)
                """
            try db.execute(
                sql: sql, arguments: ["r1", "R1", "https://example.com/x", true, Date(timeIntervalSince1970: 1)])
            try db.execute(
                sql: sql, arguments: ["r2", "R2", "https://example.com/x/", true, Date(timeIntervalSince1970: 2)])
            try db.execute(sql: sql, arguments: ["empty1", "E1", "", true, Date(timeIntervalSince1970: 3)])
            try db.execute(sql: sql, arguments: ["empty2", "E2", "", true, Date(timeIntervalSince1970: 4)])
        }
        try migrator.migrate(queue)
        let ids = try queue.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM rss_item ORDER BY id")
        }
        XCTAssertEqual(ids, ["empty1", "empty2", "r1"])
    }

    func testV6IsIdempotentAndV7KeepsNullWhenFeedHasNoTimestamp() throws {
        let queue = try DatabaseQueue()
        let migrator = AppDatabase.makeMigrator()
        try migrator.migrate(queue, upTo: "v5")
        try queue.write { db in
            let sql = """
                INSERT INTO rss_item
                    (id, title, link, item_description, pub_date, feed_name, is_read, date_known, created_at)
                VALUES (?, ?, ?, '', '2026-12-01 00:00:00', ?, 1, 1, NULL)
                """
            try db.execute(sql: sql, arguments: ["only", "Only", "https://example.com/only", "Feed"])
        }
        try migrator.migrate(queue)
        let row = try queue.read { db in
            try Row.fetchOne(db, sql: "SELECT id, created_at FROM rss_item")
        }
        XCTAssertEqual(row?["id"] as String?, "only")
        XCTAssertNil(row?["created_at"] as Date?)
    }

    func testV7BackfillsMissingCreatedAtFromFeedEarliest() throws {
        let queue = try migrateAndSeed()
        let createdAt = try queue.read { db in
            try Date.fetchOne(
                db,
                sql: "SELECT created_at FROM rss_item WHERE id = ?",
                arguments: ["unknown"]
            )
        }
        XCTAssertEqual(createdAt?.timeIntervalSince1970, 20)
    }
}
