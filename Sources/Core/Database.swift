import Foundation
import GRDB

public final class AppDatabase {
    public static let shared = AppDatabase()
    public var dbQueue: DatabaseQueue!

    private init() {}

    public func setup() throws {
        try FileManager.default.createDirectory(
            at: AppPaths.configDir, withIntermediateDirectories: true,
        )
        let dbPath = AppPaths.database.path
        dbQueue = try SQLiteFactory.open(path: dbPath)
        try migrator.migrate(dbQueue)
        debugLog("[Database] Opened at \(dbPath)")
    }

    // MARK: - Migrations

    private var migrator: DatabaseMigrator { Self.makeMigrator() }

    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            // Clipboard items
            try db.create(table: "clipboard_item", ifNotExists: true) { t in
                t.column("id", .text).primaryKey()
                t.column("timestamp", .datetime).notNull()
                t.column("type", .text).notNull() // text / file / image
                t.column("content", .blob).notNull()
                t.column("application", .text)
                t.column("search_text", .text) // Plain-text content index
            }
            try db.execute(
                literal: """
                    CREATE INDEX IF NOT EXISTS idx_clipboard_timestamp
                    ON clipboard_item(timestamp DESC)
                """,
            )

            // Stage items
            try db.create(table: "stage_item", ifNotExists: true) { t in
                t.column("id", .text).primaryKey()
                t.column("timestamp", .datetime).notNull()
                t.column("type", .text).notNull() // text / fileURL
                t.column("content", .blob).notNull()
            }
            try db.execute(
                literal: """
                    CREATE INDEX IF NOT EXISTS idx_stage_timestamp
                    ON stage_item(timestamp DESC)
                """,
            )

            // RSS items
            try db.create(table: "rss_item", ifNotExists: true) { t in
                t.column("id", .text).primaryKey()
                t.column("title", .text).notNull()
                t.column("link", .text).notNull()
                t.column("item_description", .text).notNull()
                t.column("pub_date", .datetime).notNull()
                t.column("feed_name", .text).notNull()
                t.column("is_read", .boolean).notNull().defaults(to: false)
            }
            try db.execute(
                literal: """
                    CREATE INDEX IF NOT EXISTS idx_rss_pubdate
                    ON rss_item(pub_date DESC)
                """,
            )
        }

        migrator.registerMigration("v2") { db in
            try db.create(table: "task_state", ifNotExists: true) { t in
                t.column("task_name", .text).primaryKey()
                t.column("last_fire", .double).notNull()
            }
        }

        migrator.registerMigration("v3") { db in
            // Cross-feed duplicates share link but have different guids.
            try db.execute(
                literal: """
                    DELETE FROM rss_item
                    WHERE link <> ''
                      AND rowid NOT IN (
                          SELECT COALESCE(MAX(CASE WHEN is_read = 0 THEN rowid END), MIN(rowid))
                          FROM rss_item WHERE link <> '' GROUP BY link
                      )
                    """,
            )
        }

        migrator.registerMigration("v4") { db in
            try db.execute(
                sql: """
                        ALTER TABLE rss_item
                        ADD COLUMN date_known BOOLEAN NOT NULL DEFAULT 1
                    """,
            )
            try db.execute(
                sql: "UPDATE rss_item SET date_known = 0 WHERE pub_date <= ?",
                arguments: [RSSItem.unknownDate],
            )
        }

        migrator.registerMigration("v5") { db in
            try db.execute(
                sql: """
                        ALTER TABLE rss_item
                        ADD COLUMN created_at DATETIME
                    """,
            )
            try db.execute(
                sql: """
                        UPDATE rss_item SET created_at = pub_date
                        WHERE created_at IS NULL AND date_known = 1
                    """,
            )
        }

        migrator.registerMigration("v6") { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT rowid AS rowid, link, is_read FROM rss_item",
            )
            var groups: [String: [(rowid: Int64, isRead: Bool)]] = [:]
            var keep = Set<Int64>()
            for row in rows {
                let rowid: Int64 = row["rowid"]
                let link: String = row["link"]
                let isRead: Bool = row["is_read"] ?? false
                let key = Self.migrationNormalizeURL(link)
                if key.isEmpty {
                    keep.insert(rowid)
                    continue
                }
                groups[key, default: []].append((rowid, isRead))
            }
            for entries in groups.values {
                if let unread = entries.filter({ !$0.isRead }).map(\.rowid).max() {
                    keep.insert(unread)
                } else if let oldest = entries.map(\.rowid).min() {
                    keep.insert(oldest)
                }
            }
            for row in rows {
                let rowid: Int64 = row["rowid"]
                if !keep.contains(rowid) {
                    try db.execute(
                        sql: "DELETE FROM rss_item WHERE rowid = ?",
                        arguments: [rowid],
                    )
                }
            }
        }

        migrator.registerMigration("v7") { db in
            let earliestRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT feed_name, MIN(created_at) AS earliest
                    FROM rss_item WHERE created_at IS NOT NULL
                    GROUP BY feed_name
                    """,
            )
            var earliest: [String: DatabaseValue] = [:]
            for row in earliestRows {
                let feed: String = row["feed_name"]
                let value: DatabaseValue = row["earliest"]
                if !value.isNull {
                    earliest[feed] = value
                }
            }
            let nullRows = try Row.fetchAll(
                db,
                sql: "SELECT rowid, feed_name FROM rss_item WHERE created_at IS NULL",
            )
            for row in nullRows {
                let feed: String = row["feed_name"]
                guard let value = earliest[feed] else { continue }
                let rowid: Int64 = row["rowid"]
                try db.execute(
                    sql: "UPDATE rss_item SET created_at = ? WHERE rowid = ?",
                    arguments: [value, rowid],
                )
            }
        }

        return migrator
    }

    /// Frozen copy of the URL dedup key used by migration v6.
    static func migrationNormalizeURL(_ url: String) -> String {
        var value = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = value.firstIndex(of: "#") {
            value = String(value[..<hash])
        }
        let queryStart = value.firstIndex(of: "?")
        let path = queryStart.map { String(value[..<$0]) } ?? value
        let query = queryStart.map { String(value[$0...]) } ?? ""
        var normalized = path
        if let schemeEnd = path.range(of: "://") {
            let scheme = path[..<schemeEnd.lowerBound].lowercased()
            let rest = path[schemeEnd.upperBound...]
            let hostEnd = rest.firstIndex(where: { $0 == "/" }) ?? rest.endIndex
            let authority = String(rest[..<hostEnd])
            let lowerAuthority: String
            if let at = authority.lastIndex(of: "@") {
                lowerAuthority =
                    String(authority[..<at])
                    + "@"
                    + String(authority[authority.index(after: at)...]).lowercased()
            } else {
                lowerAuthority = authority.lowercased()
            }
            normalized = scheme + "://" + lowerAuthority + String(rest[hostEnd...])
        }
        while normalized.hasSuffix("/"), !normalized.hasSuffix("://") {
            normalized.removeLast()
        }
        return normalized + query
    }
}
