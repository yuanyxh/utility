import Foundation
import GRDB

/// RSS manager (GRDB)
/// Headless design, for CLI and agent invocation
public final class RSSManager {
    public static let shared = RSSManager()
    private var db: DatabaseQueue {
        if let q = AppDatabase.shared.dbQueue { return q }
        try! AppDatabase.shared.setup()
        return AppDatabase.shared.dbQueue
    }

    private init() {
        EventBus.shared.subscribe(AppEvent.configDidLoad) { [weak self] in
            self?.cleanupStaleFeeds()
        }
    }

    // MARK: - Stale cleanup

    /// Delete historical items of feeds no longer present in the config
    private func cleanupStaleFeeds() {
        let configuredNames = Set(ConfigManager.shared.config.rss.feeds.map(\.name))
        let dbFeedNames: Set<String>
        do {
            dbFeedNames = try db.read { db in
                let rows = try Row.fetchAll(db, sql: "SELECT DISTINCT feed_name FROM rss_item")
                return Set(rows.compactMap { $0["feed_name"] as String? })
            }
        } catch {
            rssLog("[RSS] cleanupStaleFeeds read failed: \(error)")
            return
        }
        let stale = dbFeedNames.filter { !configuredNames.contains($0) }
        for name in stale {
            do {
                try db.write { db in
                    try db.execute(literal: "DELETE FROM rss_item WHERE feed_name = \(name)")
                }
            } catch {
                rssLog("[RSS] cleanupStaleFeeds delete '\(name)' failed: \(error)")
            }
        }
    }

    /// Outcome of one fetch sweep: what went in, and which feeds never answered.
    public struct RSSFetchReport {
        public let inserted: [RSSItem]
        public let succeeded: Int
        public let failedFeeds: [String]

        public var total: Int {
            succeeded + failedFeeds.count
        }

        /// Every configured feed failed; an outage, not an empty day.
        public var isTotalFailure: Bool {
            total > 0 && succeeded == 0
        }
    }

    /// Fetch all subscription feeds, merge new items into the database.
    /// A feed that fails twice is reported instead of being silently dropped.
    @discardableResult
    public func fetchAll() async throws -> RSSFetchReport {
        let feeds = ConfigManager.shared.config.rss.feeds
        guard !feeds.isEmpty else {
            return RSSFetchReport(inserted: [], succeeded: 0, failedFeeds: [])
        }

        var allNew: [RSSItem] = []
        var succeeded = 0
        var failedFeeds: [String] = []

        for feed in feeds {
            guard let url = URL(string: feed.url) else {
                failedFeeds.append(feed.name)
                continue
            }
            if let inserted = await fetch(feed: feed, url: url) {
                succeeded += 1
                allNew.append(contentsOf: inserted)
            } else {
                failedFeeds.append(feed.name)
            }
        }

        return RSSFetchReport(inserted: allNew, succeeded: succeeded, failedFeeds: failedFeeds)
    }

    /// One feed with a single retry; nil means it failed both times.
    private func fetch(feed: RSSFeedConfig, url: URL) async -> [RSSItem]? {
        for attempt in 0...1 {
            if Task.isCancelled { return nil }
            do {
                let resp = try await HTTP.get(url: url)
                guard let parsed = RSSParser().parseStrict(data: resp.data, feedName: feed.name)
                else {
                    rssLog("[RSS] Unparseable feed \(feed.name)")
                    return nil
                }
                return try addIfNew(parsed)
            } catch {
                rssLog("[RSS] Failed to fetch \(feed.name) (attempt \(attempt + 1)): \(error)")
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        return nil
    }

    /// Deduplicated insert of new items
    private func addIfNew(_ items: [RSSItem]) throws -> [RSSItem] {
        let maxAgeDays = ConfigManager.shared.config.rss.daily.maxAgeDays
        let now = Date()
        var markedRead = 0
        var inserted: [RSSItem] = []
        try db.write { db in
            var existingIds = Set(
                try String.fetchAll(db, sql: "SELECT id FROM rss_item")
            )
            var existingLinks = Set(
                try String.fetchAll(
                    db, sql: "SELECT link FROM rss_item WHERE link <> ''"
                ).map(RSSDigestRender.normalizeURL)
            )
            for item in items {
                let normalizedLink = RSSDigestRender.normalizeURL(item.link)
                let exists =
                    existingIds.contains(item.id)
                    || (!normalizedLink.isEmpty && existingLinks.contains(normalizedLink))
                if exists { continue }
                var item = item
                if Self.isOutsideDigestWindow(item, maxAgeDays: maxAgeDays, now: now) {
                    item.isRead = true
                    markedRead += 1
                }
                try item.insert(db)
                inserted.append(item)
                existingIds.insert(item.id)
                if !normalizedLink.isEmpty {
                    existingLinks.insert(normalizedLink)
                }
            }
        }
        if markedRead > 0 {
            rssLog(
                "[RSS] marked \(markedRead) fetched items read (outside \(maxAgeDays)-day window)"
            )
        }
        return inserted
    }

    /// Newly fetched items published before the digest window never enter a digest; mark them read.
    static func isOutsideDigestWindow(_ item: RSSItem, maxAgeDays: Int, now: Date = Date()) -> Bool {
        guard maxAgeDays > 0, item.dateKnown else { return false }
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -maxAgeDays, to: now)
        else { return false }
        return item.pubDate < cutoff
    }

    // MARK: - Query

    /// Unread items, optionally limited by publication window (0 = no limit).
    /// Rows whose date failed to parse have `dateKnown = false` and bypass the window.
    public func unread(maxAgeDays: Int = 0) throws -> [RSSItem] {
        let cutoff = maxAgeDays > 0
            ? Calendar.current.date(byAdding: .day, value: -maxAgeDays, to: Date())
            : nil
        return try db.read { db in
            var request = RSSItem.filter(Column("is_read") == false)
            if let cutoff {
                request = request.filter(
                    sql: "pub_date >= ? OR date_known = ?",
                    arguments: [cutoff, false],
                )
            }
            return try request.order(Column("pub_date").desc).fetchAll(db)
        }
    }

    public func all() throws -> [RSSItem] {
        try db.read { db in
            try RSSItem
                .order(Column("pub_date").desc)
                .fetchAll(db)
        }
    }

    public func markAsRead(_ id: String) throws {
        try db.write { db in
            try db.execute(literal: "UPDATE rss_item SET is_read = 1 WHERE id = \(id)")
        }
    }

    public func markAllAsRead() throws {
        try db.write { db in
            try db.execute(literal: "UPDATE rss_item SET is_read = 1")
        }
    }

    public func count() throws -> Int {
        try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM rss_item") ?? 0 }
    }

    public func unreadCount() throws -> Int {
        try db.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM rss_item WHERE is_read = 0") ?? 0
        }
    }
}
