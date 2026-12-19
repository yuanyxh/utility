import Foundation

/// Failures that must surface as a failed task instead of an empty digest.
enum RSSDigestError: LocalizedError {
    case fetchFailed(failed: Int, total: Int)
    case qualityUnavailable
    case invalidDay(String)

    var errorDescription: String? {
        switch self {
        case .fetchFailed(let failed, let total):
            "all \(total) feeds failed to fetch (\(failed) failed)"
        case .qualityUnavailable:
            "quality scoring unavailable; digest aborted"
        case .invalidDay(let value):
            "invalid digest date: \(value)"
        }
    }
}

/// RSS daily digest pipeline: fetch -> classify -> expand -> read -> score -> summarize -> render.
final class RSSDigestService {
    static let shared = RSSDigestService()

    private let client = MCPClient.shared

    private init() {}

    private struct Entry {
        var title: String
        var link: String
        var feed: String
        var text: String = ""
        var dateKnown: Bool = true
        var titleTranslation: String = ""
        var keepReason: String = ""
    }

    private struct SummaryPayload {
        var titleTranslation: String
        var summary: String
        var keepReason: String
    }

    func run(fetch: Bool = true, dryRun: Bool = false, day: String? = nil) async throws -> String {
        L10n.setup()
        let cfg = ConfigManager.shared.config.rss.daily
        let today = day ?? Self.dayString(Date())
        guard Self.isValidDay(today) else { throw RSSDigestError.invalidDay(today) }
        let root = try outputRoot(cfg)
        let archive = RSSDigestRender.archivePath(root: root, day: today)

        var fetchReport: RSSManager.RSSFetchReport?
        if fetch, !dryRun {
            let report = try await RSSManager.shared.fetchAll()
            fetchReport = report
            debugLog(
                "[RSS] fetched \(report.inserted.count) new items, "
                    + "feeds ok=\(report.succeeded) failed=\(report.failedFeeds.count)"
            )
            if report.isTotalFailure {
                throw RSSDigestError.fetchFailed(failed: report.failedFeeds.count, total: report.total)
            }
        }
        let partialFailure: (failed: Int, total: Int)? = {
            guard let report = fetchReport, !report.failedFeeds.isEmpty else { return nil }
            return (report.failedFeeds.count, report.total)
        }()
        if let partialFailure {
            debugLog("[RSS] partial fetch failure: failed=\(partialFailure.failed)/\(partialFailure.total)")
        }

        let items = try RSSManager.shared.unread(maxAgeDays: cfg.maxAgeDays)
        let history = RSSDigestRender.collectHistoryURLs(root: root, exclude: archive)

        var filtered: [RSSDigestRender.Filtered] = []
        let (candidates, initialSeen) = prefilter(items, history: history, filtered: &filtered)
        var seen = initialSeen
        debugLog("[RSS] unread=\(items.count) candidates=\(candidates.count) prefiltered=\(filtered.count)")

        var failed: [RSSDigestRender.Failed] = []
        if dryRun {
            return "dry-run: unread=\(items.count) candidates=\(candidates.count)"
        }
        let entries = candidates.map { item in
            Entry(
                title: item.title,
                link: item.link,
                feed: item.feedName,
                dateKnown: item.dateKnown
            )
        }
        var pages = await fetchPages(
            entries.map(\.link),
            maxChars: cfg.articleMaxChars,
            timeout: TimeInterval(cfg.fetchTimeout),
            width: cfg.maxConcurrency,
            fit: false
        )
        var ready: [(entry: Entry, text: String)] = []
        for entry in entries {
            guard let text = pages.bodies[entry.link] else {
                failed.append(
                    RSSDigestRender.Failed(
                        title: entry.title,
                        url: entry.link,
                        titleTranslation: entry.titleTranslation,
                        failure: Self.failureText(pages.failures[entry.link])
                    ))
                continue
            }
            ready.append((entry, text))
        }
        let scored = await scoreEntries(ready, cfg: cfg)
        guard scored.responded || ready.isEmpty else {
            throw RSSDigestError.qualityUnavailable
        }
        var articlesReady: [(entry: Entry, text: String)] = []
        var articleResults: [Int: QualityScoreResult] = [:]
        var digestReady: [(entry: Entry, text: String)] = []
        for (index, item) in ready.enumerated() {
            let result = scored.results[index]
            if let result, Self.isDigest(result) {
                digestReady.append(item)
            } else {
                articleResults[articlesReady.count] = result
                articlesReady.append(item)
            }
        }
        if !digestReady.isEmpty {
            var expanded: [Entry] = []
            for (entry, text) in digestReady {
                let links = await digestLinks(
                    feed: entry.feed,
                    page: text,
                    limit: cfg.maxDigestLinks,
                    cfg: cfg
                )
                guard !links.isEmpty else {
                    filtered.append(filteredEntry(entry, L10n.RSS.filterDigestNoLinks))
                    continue
                }
                for link in links {
                    let key = RSSDigestRender.normalizeURL(link.url)
                    if history.contains(key) || seen.contains(key) { continue }
                    seen.insert(key)
                    expanded.append(
                        Entry(title: link.title, link: link.url, feed: entry.feed)
                    )
                }
            }
            if !expanded.isEmpty {
                let linkPages = await fetchPages(
                    expanded.map(\.link),
                    maxChars: cfg.articleMaxChars,
                    timeout: TimeInterval(cfg.fetchTimeout),
                    width: cfg.maxConcurrency,
                    fit: false
                )
                pages.bodies.merge(linkPages.bodies) { current, _ in current }
                pages.failures.merge(linkPages.failures) { current, _ in current }
                var linkReady: [(entry: Entry, text: String)] = []
                for entry in expanded {
                    guard let text = linkPages.bodies[entry.link] else {
                        failed.append(
                            RSSDigestRender.Failed(
                                title: entry.title,
                                url: entry.link,
                                titleTranslation: entry.titleTranslation,
                                failure: Self.failureText(linkPages.failures[entry.link])
                            ))
                        continue
                    }
                    linkReady.append((entry, text))
                }
                let linkScored = await scoreEntries(linkReady, cfg: cfg)
                guard linkScored.responded || linkReady.isEmpty else {
                    throw RSSDigestError.qualityUnavailable
                }
                for (index, item) in linkReady.enumerated() {
                    articleResults[articlesReady.count] = linkScored.results[index]
                    articlesReady.append(item)
                }
                if !linkScored.traceId.isEmpty {
                    debugLog("[RSS] digest links scored=\(linkReady.count) trace=\(linkScored.traceId)")
                }
            }
        }
        let kept = selectByQuality(
            articlesReady.map(\.entry), results: articleResults, cfg: cfg, filtered: &filtered
        )
        let trace = scored.traceId
        debugLog(
            "[RSS] quality done scored=\(ready.count) digest=\(digestReady.count) "
                + "keep=\(kept.count) filtered=\(filtered.count) trace=\(trace)"
        )
        var articles = await prepareArticles(
            kept,
            fetched: pages,
            cfg: cfg,
            failed: &failed
        )
        await translateTitles(&articles, filtered: &filtered, failed: &failed, cfg: cfg)

        let merged = mergeWithExisting(
            articles, filtered: filtered, failed: failed, archive: archive
        )
        let text = RSSDigestRender.render(
            day: today,
            articles: merged.articles,
            filtered: merged.filtered,
            failed: merged.failed,
            fetchFailure: partialFailure,
        )
        try write(text, to: archive)
        if cfg.markRead {
            for item in items {
                try? RSSManager.shared.markAsRead(item.id)
            }
        }
        let summary =
            "rss daily: \(archive.path) articles=\(merged.articles.count) "
            + "filtered=\(merged.filtered.count) failed=\(merged.failed.count) "
            + "failedFeeds=\(partialFailure?.failed ?? 0)"
        debugLog("[RSS] \(summary)")
        let reasonCounts = Dictionary(grouping: merged.filtered, by: \.reason)
            .mapValues(\.count)
            .sorted { $0.value > $1.value }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")
        debugLog("[RSS] filter reasons: \(reasonCounts)")
        return summary
    }

    /// Drop link-less, already-archived, and repeated entries before any LLM call.
    private func prefilter(
        _ items: [RSSItem],
        history: Set<String>,
        filtered: inout [RSSDigestRender.Filtered]
    ) -> (candidates: [RSSItem], seen: Set<String>) {
        var candidates: [RSSItem] = []
        var seen: Set<String> = []
        for item in items {
            let link = item.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !link.isEmpty else {
                filtered.append(filteredEntry(item, L10n.RSS.filterNoLink))
                continue
            }
            let key = RSSDigestRender.normalizeURL(link)
            if history.contains(key) || seen.contains(key) {
                continue
            }
            seen.insert(key)
            candidates.append(item)
        }
        return (candidates, seen)
    }

    /// Summarize fetched bodies; fall back to the body preview when a summary is missing.
    private func prepareArticles(
        _ entries: [Entry],
        fetched: FetchedPages,
        cfg: RSSDailyConfig,
        failed: inout [RSSDigestRender.Failed]
    ) async -> [RSSDigestRender.Article] {
        var ready: [Entry] = []
        for entry in entries {
            guard let text = fetched.bodies[entry.link] else {
                failed.append(
                    RSSDigestRender.Failed(
                        title: entry.title,
                        url: entry.link,
                        titleTranslation: entry.titleTranslation,
                        failure: Self.failureText(fetched.failures[entry.link])
                    ))
                continue
            }
            var entry = entry
            entry.text = RSSBodyBudget.fit(text, limit: cfg.articleMaxChars)
            ready.append(entry)
        }

        let summaries = await summarize(ready, cfg: cfg)
        let previews = await translatedPreviews(ready, cfg: cfg)
        var articles: [RSSDigestRender.Article] = []
        for entry in ready {
            let payload = summaries[entry.link]
            let summary = payload?.summary.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if summary.isEmpty {
                debugLog("[RSS] summary fallback \(entry.link)")
            }
            let rawTranslation =
                (payload?.titleTranslation ?? "").isEmpty
                ? entry.titleTranslation : (payload?.titleTranslation ?? "")
            let translation = Self.acceptedTitleTranslation(
                rawTranslation, for: entry.title, target: translationTarget
            )
            let keepReason =
                (payload?.keepReason ?? "").isEmpty
                ? entry.keepReason : (payload?.keepReason ?? "")
            articles.append(
                RSSDigestRender.Article(
                    title: entry.title,
                    url: entry.link,
                    titleTranslation: translation,
                    summary: summary,
                    keepReason: keepReason,
                    preview: previews[entry.link]
                        ?? RSSDigestRender.previewMarkdown(entry.text, limit: cfg.previewChars),
                    dateKnown: entry.dateKnown
                )
            )
        }
        return articles
    }

    /// Translate formatted previews into the configured first language.
    private func translatedPreviews(
        _ entries: [Entry],
        cfg: RSSDailyConfig
    ) async -> [String: String] {
        let source = translationSource
        let target = translationTarget
        let items = entries.map {
            (
                link: $0.link,
                preview: RSSDigestRender.previewMarkdown($0.text, limit: cfg.previewChars),
            )
        }
        var results: [String: String] = [:]
        let width = max(1, cfg.maxConcurrency)
        var start = 0
        while start < items.count {
            let chunk = Array(items[start..<min(start + width, items.count)])
            await withTaskGroup(of: (String, String).self) { group in
                for item in chunk {
                    group.addTask { [client] in
                        let translated = await Self.translatePreview(
                            client: client,
                            text: item.preview,
                            source: source,
                            target: target,
                            cfg: cfg
                        )
                        return (item.link, translated)
                    }
                }
                for await (link, preview) in group {
                    results[link] = preview
                }
            }
            start += width
        }
        return results
    }

    private static func translatePreview(
        client: MCPClient,
        text: String,
        source: String,
        target: String,
        cfg: RSSDailyConfig
    ) async -> String {
        guard !text.isEmpty else { return "" }
        guard
            let effectiveSource = previewSourceLanguage(
                text: text, configured: source, target: target
            )
        else { return text }
        let prompt = PromptManager.shared.prompt(
            for: "translate",
            variables: ["source": effectiveSource, "target": target],
        )
        guard !prompt.isEmpty else { return text }
        do {
            let translated = try await client.chat(
                prompt: text,
                system: prompt,
                maxTokens: min(4096, max(512, text.count * 2)),
                timeout: TimeInterval(cfg.llmTimeout),
                extraBody: [
                    "thinking": ["type": "enabled"],
                    "reasoning_effort": "low",
                ],
                label: "rss_preview"
            )
            let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return text }
            let accepted = preferredTranslation(trimmed, original: text, target: target)
            if accepted != trimmed {
                debugLog("[RSS] preview translation rejected: output is not \(target)")
            }
            return RSSDigestRender.previewMarkdown(accepted, limit: cfg.previewChars)
        } catch {
            debugLog("[RSS] preview translation failed: \(error)")
            return text
        }
    }

    static func previewSourceLanguage(text: String, configured: String, target: String) -> String? {
        if TextLanguage.isTargetLanguage(text, target: target) { return nil }
        let configuredCode = configured.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !configuredCode.isEmpty, configuredCode != "auto" {
            if TextLanguage.baseCode(configuredCode) == TextLanguage.baseCode(target) {
                return nil
            }
            return configured
        }
        return TextLanguage.dominantBaseCode(of: text) ?? "auto"
    }

    static func preferredTranslation(_ output: String, original: String, target: String) -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return original }
        if TextLanguage.isDifferentLanguage(trimmed, target: target) { return original }
        return trimmed
    }

    private var translationSource: String {
        let value = ConfigManager.shared.config.translation.sourceLang
        return value.isEmpty ? "auto" : value
    }

    private var translationTarget: String {
        let first = ConfigManager.shared.config.translation.firstLang
        guard !first.isEmpty, first != "auto" else {
            return L10n.currentLanguage.hasPrefix("zh") ? "zh" : "en"
        }
        return first
    }

    // MARK: - LLM steps

    private func scoreEntries(
        _ entries: [(entry: Entry, text: String)],
        cfg: RSSDailyConfig
    ) async -> (
        results: [Int: QualityScoreResult], responded: Bool, traceId: String
    ) {
        var results: [Int: QualityScoreResult] = [:]
        var responded = false
        var traceId = ""
        guard !entries.isEmpty else { return (results, responded, traceId) }
        let timeout = RSSQualitySelection.clampedTimeout(cfg.quality.timeout)
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        let rawLimit = RSSQualitySelection.clampedMaxItems(cfg.quality.maxItems)
        let limit = rawLimit == 0 ? entries.count : min(entries.count, rawLimit)
        if limit < entries.count {
            debugLog("[RSS] quality cap \(limit)/\(entries.count)")
        }
        let batchSize = RSSQualitySelection.clampedBatchSize(cfg.quality.batchSize)
        let maxChars = RSSQualitySelection.clampedMaxChars(cfg.quality.maxChars)
        for range in RSSQualitySelection.chunkRanges(count: limit, size: batchSize) {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                debugLog("[RSS] quality deadline reached at \(range.lowerBound)")
                break
            }
            let chunk = Array(entries[range])
            let items = chunk.enumerated().map { offset, item in
                let raw = item.text
                return QualityScoreItem(
                    id: String(range.lowerBound + offset),
                    text: String(raw.prefix(maxChars)),
                    title: item.entry.title,
                    source: item.entry.feed,
                    truncated: RSSBodyBudget.exceedsLimit(raw, limit: maxChars)
                )
            }
            do {
                let response = try await client.qualityScoreBatch(
                    items,
                    profile: cfg.quality.profile,
                    maxChars: maxChars,
                    reasonLanguage: translationTarget,
                    timeout: min(remaining, TimeInterval(timeout)),
                    filterTypes: cfg.filterTypes
                )
                if let id = response.traceId, !id.isEmpty { traceId = id }
                if response.ok, let list = response.results {
                    for item in list {
                        guard let index = Int(item.id), index >= 0, index < entries.count
                        else { continue }
                        results[index] = item
                        if item.ok { responded = true }
                    }
                    let okCount = list.filter(\.ok).count
                    debugLog(
                        "[RSS] quality batch \(range.lowerBound)..<\(range.upperBound) "
                            + "ok=\(okCount)/\(list.count) trace=\(response.traceId ?? "")"
                    )
                } else {
                    debugLog("[RSS] quality batch rejected: \(response.errorCode ?? "unknown")")
                }
            } catch {
                debugLog("[RSS] quality batch failed \(range): \(error)")
            }
        }
        return (results, responded, traceId)
    }

    private func selectByQuality(
        _ entries: [Entry],
        results: [Int: QualityScoreResult],
        cfg: RSSDailyConfig,
        filtered: inout [RSSDigestRender.Filtered]
    ) -> [Entry] {
        var kept: [Entry] = []
        let fallback = L10n.RSS.filterNoLongTermValue
        let threshold = RSSQualitySelection.clampedThreshold(cfg.quality.threshold)
        let configured = cfg.filterTypes
        for (index, entry) in entries.enumerated() {
            let result = results[index]
            if let result, Self.isDigest(result) {
                filtered.append(filteredEntry(entry, L10n.RSS.filterOther))
                continue
            }
            if let category = RSSQualitySelection.excludedCategory(result) {
                filtered.append(
                    filteredEntry(
                        entry,
                        RSSQualitySelection.excludedCategoryReason(category)
                    ))
                continue
            }
            if let type = RSSQualitySelection.hardType(result, configured: configured) {
                filtered.append(filteredEntry(entry, type))
                continue
            }
            let outcome = RSSQualitySelection.outcome(
                result: result,
                threshold: threshold,
                onError: cfg.quality.onError,
                fallbackReason: fallback,
                deduction: result?.deduction
            )
            switch outcome {
            case .keep:
                var keptEntry = entry
                if keptEntry.keepReason.isEmpty,
                    let reason = results[index]?.reasons?.first(where: {
                        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    })
                {
                    keptEntry.keepReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                kept.append(keptEntry)
            case .filter:
                let result = results[index]
                let text: String
                if result?.ok != true {
                    text = L10n.RSS.filterScoreFailed
                } else if let mapped = RSSQualitySelection.signalReason(result) {
                    text = mapped
                } else {
                    text = L10n.RSS.filterLowQuality
                }
                filtered.append(filteredEntry(entry, text))
            }
        }
        return kept
    }

    private func summarize(_ entries: [Entry], cfg: RSSDailyConfig) async -> [String: SummaryPayload] {
        var results: [String: SummaryPayload] = [:]
        let batch = max(1, cfg.summaryBatch)
        var start = 0
        while start < entries.count {
            let chunk = Array(entries[start..<min(start + batch, entries.count)])
            results.merge(await summarizeChunk(chunk, cfg: cfg)) { _, new in new }
            start += batch
        }
        return results
    }

    /// Summarize one batch; entries the model skipped are re-requested in halves.
    private func summarizeChunk(
        _ chunk: [Entry],
        cfg: RSSDailyConfig,
        depth: Int = 0
    ) async -> [String: SummaryPayload] {
        guard !chunk.isEmpty else { return [:] }
        let perItem = max(1000, cfg.quality.maxChars / max(1, cfg.summaryBatch))
        let blocks = chunk.enumerated().map { index, entry in
            "[\(index)] Title: \(entry.title)\n"
                + "Feed: \(entry.feed)\n"
                + "Body:\n\(String(entry.text.prefix(perItem)))"
        }
        let tokens = min(4000, max(1000, chunk.count * 400))
        let parsed = await chatJSON(
            "rss_summary",
            [
                "items_text": blocks.joined(separator: "\n\n"),
                "source_lang": translationSource,
                "target_lang": translationTarget,
            ],
            label: "rss_summary",
            maxTokens: tokens,
            cfg: cfg
        )
        var results: [String: SummaryPayload] = [:]
        for item in parsed?["items"] as? [[String: Any]] ?? [] {
            guard let index = Self.intValue(item["index"]), index >= 0, index < chunk.count else {
                continue
            }
            results[chunk[index].link] = SummaryPayload(
                titleTranslation: ((item["title_translation"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespaces),
                summary: ((item["summary"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespaces),
                keepReason: ((item["keep_reason"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespaces)
            )
        }
        // A rejected batch can return fewer items than requested; retry only those.
        let missing = chunk.filter { results[$0.link] == nil }
        if missing.isEmpty { return results }
        guard depth < 2 else {
            debugLog("[RSS] summary still missing \(missing.count) entries at depth \(depth)")
            return results
        }
        if missing.count == 1 {
            let retried = await summarizeChunk(missing, cfg: cfg, depth: depth + 1)
            results.merge(retried) { _, new in new }
            if retried.isEmpty {
                debugLog("[RSS] summary missing for \(missing[0].link)")
            }
            return results
        }
        let mid = missing.count / 2
        var split = await summarizeChunk(Array(missing[..<mid]), cfg: cfg, depth: depth + 1)
        split.merge(await summarizeChunk(Array(missing[mid...]), cfg: cfg, depth: depth + 1)) { _, new in new }
        results.merge(split) { _, new in new }
        return results
    }

    private enum TitleSlot {
        case article(Int)
        case filtered(Int)
        case failed(Int)
    }

    /// Fill missing article/filtered/failed title translations.
    private func translateTitles(
        _ articles: inout [RSSDigestRender.Article],
        filtered: inout [RSSDigestRender.Filtered],
        failed: inout [RSSDigestRender.Failed],
        cfg: RSSDailyConfig
    ) async {
        var slots: [(slot: TitleSlot, title: String)] = []
        for index in articles.indices
        where articles[index].titleTranslation.isEmpty
            && !articles[index].title.isEmpty
            && needsTranslation(articles[index].title)
        {
            slots.append((.article(index), articles[index].title))
        }
        for index in filtered.indices
        where filtered[index].titleTranslation.isEmpty
            && !filtered[index].title.isEmpty
            && needsTranslation(filtered[index].title)
        {
            slots.append((.filtered(index), filtered[index].title))
        }
        for index in failed.indices
        where failed[index].titleTranslation.isEmpty
            && !failed[index].title.isEmpty
            && needsTranslation(failed[index].title)
        {
            slots.append((.failed(index), failed[index].title))
        }
        guard !slots.isEmpty else { return }
        let batch = max(1, cfg.filterBatch)
        var start = 0
        while start < slots.count {
            let chunk = Array(slots[start..<min(start + batch, slots.count)])
            let lines = chunk.enumerated().map { offset, item in
                "[\(offset)] \(item.title)"
            }
            let parsed = await chatJSON(
                "rss_titles",
                [
                    "items_text": lines.joined(separator: "\n"),
                    "source_lang": translationSource,
                    "target_lang": translationTarget,
                ],
                label: "rss_titles",
                maxTokens: min(4000, max(800, chunk.count * 60)),
                cfg: cfg
            )
            if let items = parsed?["items"] as? [[String: Any]] {
                for item in items {
                    guard let offset = Self.intValue(item["index"]),
                        offset >= 0, offset < chunk.count,
                        let translation = (item["title_translation"] as? String)?
                            .trimmingCharacters(in: .whitespaces),
                        !translation.isEmpty
                    else { continue }
                    let accepted = Self.acceptedTitleTranslation(
                        translation, for: chunk[offset].title, target: translationTarget
                    )
                    guard !accepted.isEmpty else { continue }
                    switch chunk[offset].slot {
                    case .article(let index):
                        articles[index].titleTranslation = accepted
                    case .filtered(let index):
                        filtered[index].titleTranslation = accepted
                    case .failed(let index):
                        failed[index].titleTranslation = accepted
                    }
                }
            }
            start += batch
        }
    }

    private func needsTranslation(_ title: String) -> Bool {
        Self.needsTitleTranslation(title, target: translationTarget)
    }

    static func needsTitleTranslation(_ title: String, target: String) -> Bool {
        guard !TextLanguage.isTargetLanguage(title, target: target) else { return false }
        if let detected = TextLanguage.dominantBaseCode(of: title) {
            return detected != TextLanguage.baseCode(target)
        }
        guard target.hasPrefix("zh") else { return true }
        return !TranslationRetryPolicy.containsCJK(title)
    }

    static func acceptedTitleTranslation(
        _ translation: String, for title: String, target: String
    ) -> String {
        let trimmed = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != title,
            needsTitleTranslation(title, target: target)
        else { return "" }
        if TextLanguage.isDifferentLanguage(trimmed, target: target) { return "" }
        return trimmed
    }

    private func chatJSON(
        _ feature: String,
        _ variables: [String: String],
        label: String,
        maxTokens: Int,
        cfg: RSSDailyConfig
    ) async -> [String: Any]? {
        guard let prompt = RSSPrompt.render(feature, variables) else {
            debugLog("[RSS] prompt missing: \(feature)")
            return nil
        }
        for attempt in 0..<2 {
            do {
                let raw = try await client.chat(
                    prompt: prompt,
                    maxTokens: maxTokens,
                    timeout: TimeInterval(cfg.llmTimeout),
                    disableThinking: true,
                    extraBody: ["thinking": ["type": "disabled"]],
                    label: label
                )
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    debugLog("[RSS] \(label) empty response try \(attempt + 1)")
                    continue
                }
                if let parsed = Self.jsonObject(text) { return parsed }
                debugLog("[RSS] \(label) parse failed try \(attempt + 1), tail=\(text.suffix(160))")
            } catch {
                debugLog("[RSS] \(label) call failed try \(attempt + 1): \(error)")
            }
        }
        return nil
    }

    // MARK: - Digest expansion and fetching

    private func digestLinks(
        feed: String,
        page: String,
        limit: Int,
        cfg: RSSDailyConfig
    ) async -> [(title: String, url: String)] {
        guard
            let parsed = await chatJSON(
                "rss_digest",
                ["feed_name": feed, "page_text": page],
                label: "rss_digest",
                maxTokens: 2500,
                cfg: cfg
            ), let items = parsed["links"] as? [[String: Any]]
        else {
            return []
        }
        var links: [(title: String, url: String)] = []
        var seen: Set<String> = []
        for item in items {
            let url = ((item["url"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            guard url.hasPrefix("http"), !seen.contains(url) else { continue }
            seen.insert(url)
            links.append((title: ((item["title"] as? String) ?? "").trimmingCharacters(in: .whitespaces), url: url))
            if links.count >= max(1, limit) { break }
        }
        return links
    }

    private static func isDigest(_ result: QualityScoreResult) -> Bool {
        guard result.ok else { return false }
        let value = (result.kind ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return value == "digest"
    }

    struct FetchFailure: Error {
        let errorCode: String
        let detail: String
    }

    private struct FetchedPages {
        var bodies: [String: String] = [:]
        var failures: [String: FetchFailure] = [:]
    }

    private func fetchPages(
        _ urls: [String],
        maxChars: Int,
        timeout: TimeInterval,
        width: Int,
        fit: Bool = true
    ) async -> FetchedPages {
        let unique = Array(Set(urls.filter { !$0.isEmpty }))
        var pages = FetchedPages()
        let limit = max(1, width)
        var start = 0
        while start < unique.count {
            let chunk = Array(unique[start..<min(start + limit, unique.count)])
            await withTaskGroup(of: (String, Result<String, FetchFailure>).self) { group in
                for url in chunk {
                    group.addTask { [client] in
                        let first = await Self.readPage(
                            client: client,
                            url: url,
                            timeout: timeout,
                            useProxy: false,
                            render: false
                        )
                        var firstRejection: FetchFailure?
                        if case .success(let payload) = first {
                            firstRejection = Self.rejection(payload.0, page: payload.1)
                            if firstRejection == nil, !Self.isThin(payload.0, page: payload.1) {
                                let body =
                                    fit
                                    ? RSSBodyBudget.fit(payload.0, limit: maxChars)
                                    : payload.0
                                return (url, .success(body))
                            }
                        }
                        let fallback = await Self.readPage(
                            client: client,
                            url: url,
                            timeout: max(timeout, 120),
                            useProxy: true,
                            render: true
                        )
                        switch fallback {
                        case .success(let payload):
                            if let failure = Self.rejection(payload.0, page: payload.1) {
                                return (url, .failure(failure))
                            }
                            let body =
                                fit
                                ? RSSBodyBudget.fit(payload.0, limit: maxChars)
                                : payload.0
                            return (url, .success(body))
                        case .failure(let failure):
                            if let firstRejection {
                                return (url, .failure(firstRejection))
                            }
                            if case .failure(let firstFailure) = first,
                                ["paywall", "too_short", "truncated"].contains(
                                    firstFailure.errorCode)
                            {
                                return (url, .failure(firstFailure))
                            }
                            return (url, .failure(failure))
                        }
                    }
                }
                for await (url, result) in group {
                    switch result {
                    case .success(let text):
                        pages.bodies[url] = text
                    case .failure(let failure):
                        debugLog(
                            "[RSS] fetch failed \(url): \(failure.errorCode) \(failure.detail)"
                        )
                        pages.failures[url] = failure
                    }
                }
            }
            start += limit
        }
        return pages
    }

    private static func readPage(
        client: MCPClient,
        url: String,
        timeout: TimeInterval,
        useProxy: Bool,
        render: Bool
    ) async -> Result<(String, ReadResult), FetchFailure> {
        do {
            let page = try await client.readMarkdown(
                url: url,
                maxChars: 0,
                useProxy: useProxy,
                render: render,
                timeout: timeout
            )
            guard page.ok, let markdown = page.markdown else {
                let kind = page.failureKind?.trimmingCharacters(in: .whitespaces) ?? ""
                let errorCode =
                    !kind.isEmpty && kind != "unknown" && kind != "all_tiers_failed"
                    ? kind : (page.errorCode ?? "fetch_failed")
                return .failure(
                    FetchFailure(
                        errorCode: errorCode,
                        detail: page.hint ?? page.message ?? ""
                    ))
            }
            let text = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return .failure(
                    FetchFailure(
                        errorCode: page.failureKind ?? "empty_content",
                        detail: "reader returned empty markdown"
                    ))
            }
            return .success((text, page))
        } catch {
            return .failure(
                FetchFailure(errorCode: "network_error", detail: "\(error)")
            )
        }
    }

    private static func finalAttemptStatus(_ page: ReadResult) -> String {
        let attempts = page.attempts ?? []
        let matched = attempts.last { $0.tier == page.tier } ?? attempts.last
        return (matched?.status ?? "").lowercased()
    }

    static func rejection(_ text: String, page: ReadResult) -> FetchFailure? {
        let detail = (page.warnings ?? []).joined(separator: " ")
        let code =
            [page.failureKind, page.errorCode]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && $0 != "unknown" } ?? ""
        let status = finalAttemptStatus(page)
        let lowered = code.lowercased()
        if lowered.contains("paywall") || lowered.contains("login") || lowered.contains("blocked")
            || status == "paywall"
        {
            return FetchFailure(errorCode: "paywall", detail: detail)
        }
        if lowered.contains("truncat") || page.truncated == true || status == "truncated" {
            return FetchFailure(errorCode: "truncated", detail: detail)
        }
        if lowered.contains("short") || lowered.contains("thin") || lowered.contains("empty")
            || status == "thin" || text.count < RSSBodyBudget.minBodyChars
        {
            return FetchFailure(errorCode: "too_short", detail: detail)
        }
        if !code.isEmpty {
            return FetchFailure(errorCode: code, detail: detail)
        }
        return nil
    }

    private static func isThin(_ text: String, page: ReadResult) -> Bool {
        text.count < RSSBodyBudget.minBodyChars || finalAttemptStatus(page) == "thin"
    }

    private static func failureText(_ failure: FetchFailure?) -> String {
        guard let failure else { return L10n.RSS.filterFetchFailed }
        let code = failure.errorCode.lowercased()
        if code.hasPrefix("http_") {
            let status = Int(code.dropFirst(5)) ?? 0
            if status == 404 || status == 410 { return L10n.RSS.filterLinkGone }
            if status == 401 || status == 403 || status == 429 { return L10n.RSS.filterBlocked }
            return L10n.RSS.filterFetchFailed
        }
        if code.contains("unsupported") { return L10n.RSS.filterLinkGone }
        if code.contains("login") || code.contains("blocked") || code.contains("auth") {
            return L10n.RSS.filterBlocked
        }
        if code.hasPrefix("network_") || code.contains("fetch") { return L10n.RSS.filterNetwork }
        if code.contains("paywall") { return L10n.RSS.failurePaywall }
        if code.contains("short") || code.contains("thin") || code.contains("empty") {
            return L10n.RSS.failureTooShort
        }
        if code.contains("truncat") { return L10n.RSS.failureTruncated }
        return L10n.RSS.filterFetchFailed
    }

    // MARK: - Helpers

    /// A same-day re-run appends new entries instead of replacing the archive.
    private func mergeWithExisting(
        _ articles: [RSSDigestRender.Article],
        filtered: [RSSDigestRender.Filtered],
        failed: [RSSDigestRender.Failed],
        archive: URL
    ) -> (
        articles: [RSSDigestRender.Article],
        filtered: [RSSDigestRender.Filtered],
        failed: [RSSDigestRender.Failed]
    ) {
        guard let existing = try? String(contentsOf: archive, encoding: .utf8) else {
            return (articles, filtered, failed)
        }
        var mergedArticles = RSSDigestRender.parseArticles(existing)
        var seenArticles = Set(mergedArticles.map { RSSDigestRender.normalizeURL($0.url) })
        for article in articles {
            let key = RSSDigestRender.normalizeURL(article.url)
            if seenArticles.contains(key) { continue }
            seenArticles.insert(key)
            mergedArticles.append(article)
        }
        var mergedFailed = RSSDigestRender.parseFailed(existing)
        var seenFailed = Set(mergedFailed.map(\.dedupeKey))
        for entry in failed {
            if seenArticles.contains(RSSDigestRender.normalizeURL(entry.url)) { continue }
            if seenFailed.contains(entry.dedupeKey) { continue }
            seenFailed.insert(entry.dedupeKey)
            mergedFailed.append(entry)
        }
        var mergedFiltered = RSSDigestRender.parseFiltered(existing)
        var seenFiltered = Set(mergedFiltered.map(\.dedupeKey))
        for entry in filtered {
            if seenArticles.contains(RSSDigestRender.normalizeURL(entry.url)) { continue }
            if seenFailed.contains(entry.dedupeKey) { continue }
            if seenFiltered.contains(entry.dedupeKey) { continue }
            seenFiltered.insert(entry.dedupeKey)
            mergedFiltered.append(entry)
        }
        return (mergedArticles, mergedFiltered, mergedFailed)
    }

    private func filteredEntry(
        _ item: RSSItem,
        _ reason: String
    ) -> RSSDigestRender.Filtered {
        RSSDigestRender.Filtered(
            title: item.title,
            url: item.link,
            feed: item.feedName,
            reason: reason
        )
    }

    private func filteredEntry(_ entry: Entry, _ reason: String) -> RSSDigestRender.Filtered {
        RSSDigestRender.Filtered(
            title: entry.title,
            url: entry.link,
            feed: entry.feed,
            reason: reason,
            titleTranslation: entry.titleTranslation
        )
    }

    private func outputRoot(_ cfg: RSSDailyConfig) throws -> URL {
        let configured = cfg.outputDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty {
            return URL(fileURLWithPath: (configured as NSString).expandingTildeInPath)
        }
        guard let notes = PythonScriptRunner.resolvedNotesDir() else {
            throw NSError(
                domain: "RSSDigest",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "notes directory is not configured"]
            )
        }
        return URL(fileURLWithPath: notes, isDirectory: true).appendingPathComponent("RSS")
    }

    private func write(_ text: String, to archive: URL) throws {
        try FileManager.default.createDirectory(
            at: archive.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let tmp = archive.appendingPathExtension("tmp")
        try text.write(to: tmp, atomically: true, encoding: .utf8)
        if FileManager.default.fileExists(atPath: archive.path) {
            _ = try FileManager.default.replaceItemAt(archive, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: archive)
        }
    }

    static func isValidDay(_ value: String) -> Bool {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: value) != nil
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let text = value as? String { return Int(text) }
        return nil
    }

    /// Strict parse first; on failure salvage complete objects from any array field.
    static func jsonObject(_ raw: String?) -> [String: Any]? {
        guard let raw, let start = raw.firstIndex(of: "{") else { return nil }
        let text = String(raw[start...])
        if let object = decodeObject(text) { return object }
        for (key, open) in topLevelArrays(text) {
            let objects = completeObjects(text, open: open)
            guard !objects.isEmpty else { continue }
            debugLog("[RSS] json salvaged \(objects.count) complete \(key)")
            return [key: objects]
        }
        return nil
    }

    private static func topLevelArrays(_ text: String) -> [(key: String, open: String.Index)] {
        var found: [(String, String.Index)] = []
        var depth = 0
        var index = text.startIndex
        var expectingKey = false
        while index < text.endIndex {
            let ch = text[index]
            if ch == "\"" {
                let keyStart = text.index(after: index)
                var cursor = keyStart
                var escaping = false
                while cursor < text.endIndex {
                    let current = text[cursor]
                    if escaping {
                        escaping = false
                    } else if current == "\\" {
                        escaping = true
                    } else if current == "\"" {
                        break
                    }
                    cursor = text.index(after: cursor)
                }
                guard cursor < text.endIndex else { break }
                let afterQuote = text.index(after: cursor)
                if expectingKey && depth == 1 {
                    expectingKey = false
                    let key = String(text[keyStart..<cursor])
                    var scan = afterQuote
                    while scan < text.endIndex, text[scan].isWhitespace { scan = text.index(after: scan) }
                    if scan < text.endIndex, text[scan] == ":" {
                        scan = text.index(after: scan)
                        while scan < text.endIndex, text[scan].isWhitespace {
                            scan = text.index(after: scan)
                        }
                        if scan < text.endIndex, text[scan] == "[" {
                            found.append((key, scan))
                        }
                    }
                    index = afterQuote
                    continue
                }
                index = afterQuote
                continue
            }
            switch ch {
            case "{":
                depth += 1
                if depth == 1 { expectingKey = true }
            case "}":
                depth -= 1
            case "[": depth += 1
            case "]": depth -= 1
            case ",":
                if depth == 1 { expectingKey = true }
            default: break
            }
            index = text.index(after: index)
        }
        return found
    }

    private static func decodeObject(_ text: String) -> [String: Any]? {
        if let object = parseObject(text) { return object }
        let cleaned = escapeControls(text)
        guard cleaned != text else { return nil }
        return parseObject(cleaned)
    }

    private static func parseObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Models often emit raw newlines inside string values; escape them before parsing.
    private static func escapeControls(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        var inString = false
        var escaping = false
        for ch in text {
            guard inString else {
                if ch == "\"" { inString = true }
                out.append(ch)
                continue
            }
            if escaping {
                escaping = false
                out.append(ch)
            } else if ch == "\\" {
                escaping = true
                out.append(ch)
            } else if ch == "\"" {
                inString = false
                out.append(ch)
            } else if ch == "\n" {
                out.append("\\n")
            } else if ch == "\r" {
                out.append("\\r")
            } else if ch == "\t" {
                out.append("\\t")
            } else {
                out.append(ch)
            }
        }
        return out
    }

    /// Collect every syntactically complete object inside the array at `open`.
    private static func completeObjects(_ text: String, open: String.Index) -> [[String: Any]] {
        var objects: [[String: Any]] = []
        var depth = 1
        var inString = false
        var escaping = false
        var start: String.Index?
        var index = text.index(after: open)
        while index < text.endIndex {
            let ch = text[index]
            if inString {
                if escaping {
                    escaping = false
                } else if ch == "\\" {
                    escaping = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                switch ch {
                case "\"": inString = true
                case "{":
                    if depth == 1 { start = index }
                    depth += 1
                case "}":
                    depth -= 1
                    if depth == 1, let from = start, let object = decodeObject(String(text[from...index])) {
                        objects.append(object)
                    }
                    if depth == 1 { start = nil }
                case "[": depth += 1
                case "]": depth -= 1
                default: break
                }
            }
            index = text.index(after: index)
        }
        return objects
    }
}

/// Loads a bundled feature prompt and fills its `{name}` placeholders once.
enum RSSPrompt {
    static func render(_ feature: String, _ variables: [String: String]) -> String? {
        guard let text = raw(feature),
            let regex = try? NSRegularExpression(pattern: #"\{([A-Za-z_][A-Za-z0-9_]*)\}"#)
        else { return raw(feature) }
        let source = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let literal = source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let key = source.substring(with: match.range(at: 1))
            result += literal + (variables[key] ?? source.substring(with: match.range))
            cursor = match.range.location + match.range.length
        }
        result += source.substring(from: cursor)
        return result
    }

    private static func raw(_ feature: String) -> String? {
        // SwiftPM flattens resource dirs; the language lives in the file name.
        let candidates = [L10n.currentLanguage, L10n.baselineLanguage]
        for language in candidates {
            guard
                let url = Bundle.module.url(
                    forResource: "\(feature).\(language)",
                    withExtension: "md"
                ), let text = try? String(contentsOf: url, encoding: .utf8)
            else { continue }
            return stripFrontMatter(text)
        }
        return nil
    }

    private static func stripFrontMatter(_ text: String) -> String {
        guard text.hasPrefix("---") else { return text }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else {
            return text
        }
        return lines[(end + 1)...].joined(separator: "\n")
    }
}
