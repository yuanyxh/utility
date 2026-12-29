import Foundation

/// Markdown rendering and history dedup for the RSS daily digest.
enum RSSDigestRender {
    struct Article {
        var title: String
        var url: String
        var titleTranslation: String
        /// Legacy summary; only used for pre-preview archives.
        var summary: String
        var keepReason: String = ""
        var preview: String = ""
        var dateKnown: Bool = true
    }

    struct Filtered {
        var title: String
        var url: String
        var feed: String
        var reason: String
        var titleTranslation: String = ""

        /// URL when present, otherwise the title; keeps same-day re-runs idempotent.
        var dedupeKey: String {
            let link = RSSDigestRender.normalizeURL(url)
            return link.isEmpty ? title : link
        }
    }

    struct Failed {
        var title: String
        var url: String
        var titleTranslation: String
        var failure: String

        var dedupeKey: String {
            let link = RSSDigestRender.normalizeURL(url)
            return link.isEmpty ? title : link
        }
    }

    /// Dedup key: lowercase scheme/host, strip fragment and trailing slash; keep path/query case.
    static func normalizeURL(_ url: String) -> String {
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

    /// Every URL already present in archived digests; used to skip repeat coverage.
    static func collectHistoryURLs(root: URL, exclude: URL?) -> Set<String> {
        var urls: Set<String> = []
        guard
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil
            )
        else { return urls }
        let excluded = exclude?.standardizedFileURL
        for case let path as URL in enumerator where path.pathExtension == "md" {
            if let excluded, path.standardizedFileURL == excluded { continue }
            guard let text = try? String(contentsOf: path, encoding: .utf8) else { continue }
            urls.formUnion(urlsIn(text).map(normalizeURL))
        }
        urls.remove("")
        return urls
    }

    static func archivePath(root: URL, day: String) -> URL {
        let month = Int(day.dropFirst(5).prefix(2)) ?? 1
        let quarters = [
            L10n.RSS.quarter1, L10n.RSS.quarter2, L10n.RSS.quarter3, L10n.RSS.quarter4,
        ]
        let quarter = quarters[min(max((month - 1) / 3, 0), 3)]
        return
            root
            .appendingPathComponent(String(day.prefix(4)))
            .appendingPathComponent(quarter)
            .appendingPathComponent("\(day).md")
    }

    static func decorateTitle(_ title: String, translation: String) -> String {
        let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let translated = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty, translated != base else { return base }
        return "\(base)(\(translated))"
    }

    /// Re-parse an existing digest so a re-run can merge into it instead of replacing it.
    ///
    /// Current format keeps the reason in one blockquote and the body in a
    /// fenced block; legacy blockquote archives still parse into summary.
    static func parseArticles(_ text: String) -> [Article] {
        var result: [Article] = []
        var current: Article?
        var quoteLines: [String] = []
        var fence: String?
        var previewLines: [String] = []

        func flushQuote() {
            guard var article = current, !quoteLines.isEmpty else {
                quoteLines.removeAll()
                return
            }
            if let separatorIndex = quoteLines.firstIndex(of: "---") {
                article.keepReason = quoteLines[..<separatorIndex]
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                article.preview = quoteLines[(separatorIndex + 1)...]
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                let joined =
                    quoteLines
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if article.keepReason.isEmpty {
                    article.keepReason = joined
                } else if article.preview.isEmpty {
                    article.preview = joined
                } else {
                    article.summary = joined
                }
            }
            current = article
            quoteLines.removeAll()
        }

        func flushPreview() {
            fence = nil
            guard !previewLines.isEmpty else { return }
            guard var article = current else {
                previewLines.removeAll()
                return
            }
            article.preview =
                previewLines
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            current = article
            previewLines.removeAll()
        }

        func flushArticle() {
            flushQuote()
            flushPreview()
            if let current { result.append(current) }
            current = nil
        }

        for line in text.components(separatedBy: "\n") {
            if isSectionHeader(line) { break }
            if let marker = fence {
                if isFenceClose(line, marker: marker) {
                    flushPreview()
                } else {
                    previewLines.append(line)
                }
                continue
            }
            if current != nil, let marker = openingFence(line) {
                flushQuote()
                fence = marker
                continue
            }
            if var parsed = linkParts(line) {
                flushArticle()
                let suffix = dateSuffix(in: parsed.title)
                let known = suffix == nil
                if let suffix { parsed.title.removeLast(suffix.count) }
                current = Article(
                    title: parsed.title,
                    url: parsed.url,
                    titleTranslation: "",
                    summary: "",
                    dateKnown: known
                )
            } else if line.hasPrefix(">") {
                var content = String(line.dropFirst())
                if content.hasPrefix(" ") { content.removeFirst() }
                quoteLines.append(content)
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushQuote()
            }
        }
        flushArticle()
        return result
    }

    /// Re-parse the filtered section so a re-run keeps earlier filter reasons.
    /// Supports grouped `### reason` headings as well as legacy inline reasons.
    static func parseFiltered(_ text: String) -> [Filtered] {
        var inSection = false
        var currentReason = ""
        var result: [Filtered] = []
        var pending: Int?
        for line in text.components(separatedBy: "\n") {
            if line == L10n.RSS.digestFilteredHeader {
                inSection = true
                continue
            }
            guard inSection else { continue }
            if line.hasPrefix("## ") { break }
            if line.hasPrefix("### ") {
                currentReason = String(line.dropFirst(4))
                    .trimmingCharacters(in: .whitespaces)
                pending = nil
                continue
            }
            if let note = noteLine(line), let index = pending, index < result.count {
                result[index].reason = note
                pending = nil
                continue
            }
            guard let entry = listEntry(line) else { continue }
            let reason = entry.note.isEmpty ? currentReason : entry.note
            result.append(
                Filtered(
                    title: entry.title,
                    url: entry.url,
                    feed: entry.feed,
                    reason: reason
                ))
            pending = entry.note.isEmpty && currentReason.isEmpty ? result.count - 1 : nil
        }
        return result
    }

    /// Re-parse the failed section so a re-run keeps earlier failure reasons.
    static func parseFailed(_ text: String) -> [Failed] {
        var inSection = false
        var result: [Failed] = []
        var pending: Int?
        for line in text.components(separatedBy: "\n") {
            if line == L10n.RSS.digestFailedHeader {
                inSection = true
                continue
            }
            guard inSection else { continue }
            if line.hasPrefix("## ") { break }
            if let note = noteLine(line), let index = pending, index < result.count {
                result[index].failure = note
                pending = nil
                continue
            }
            guard let entry = listEntry(line) else { continue }
            result.append(
                Failed(
                    title: entry.title,
                    url: entry.url,
                    titleTranslation: "",
                    failure: entry.note
                ))
            pending = entry.note.isEmpty ? result.count - 1 : nil
        }
        return result
    }

    private struct ListEntry {
        let title: String
        let url: String
        let feed: String
        let note: String
    }

    private static let legacyRowRegex = try? NSRegularExpression(
        pattern: #"^- (?:\[(.*?)\]\((\S+?)\)|(.+?)) — \[(.*?)\] ?(.*)$"#
    )

    private static func listEntry(_ line: String) -> ListEntry? {
        guard line.hasPrefix("- ") else { return nil }
        if let regex = legacyRowRegex {
            let range = NSRange(line.startIndex..., in: line)
            if let match = regex.firstMatch(in: line, range: range) {
                func group(_ index: Int) -> String {
                    Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
                }
                let title = group(1).isEmpty ? group(3) : group(1)
                return ListEntry(title: title, url: group(2), feed: group(4), note: group(5))
            }
        }
        if let close = line.range(of: "](", options: .backwards), line.hasSuffix(")") {
            let title = String(line[line.index(line.startIndex, offsetBy: 3)..<close.lowerBound])
            let url = String(line[close.upperBound...].dropLast())
            return ListEntry(title: title, url: url, feed: "", note: "")
        }
        return ListEntry(title: String(line.dropFirst(2)), url: "", feed: "", note: "")
    }

    private static func noteLine(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(">") else { return nil }
        let note = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
        return note.isEmpty ? nil : note
    }

    static func render(
        day: String,
        articles: [Article],
        filtered: [Filtered],
        failed: [Failed] = [],
        fetchFailure: (failed: Int, total: Int)? = nil,
    ) -> String {
        var blocks = [L10n.RSS.digestTitle(day: day)]
        if let fetchFailure {
            blocks.append(
                L10n.RSS.digestFetchFailed(
                    failed: fetchFailure.failed, total: fetchFailure.total
                ))
        }
        if articles.isEmpty && filtered.isEmpty && failed.isEmpty {
            blocks.append(L10n.RSS.digestEmpty)
        } else {
            if !articles.isEmpty {
                blocks.append(articles.map(articleBlock).joined(separator: separator))
            }
            if !filtered.isEmpty {
                blocks.append(filteredSection(filtered))
            }
            if !failed.isEmpty {
                blocks.append(
                    section(
                        header: L10n.RSS.digestFailedHeader,
                        rows: failed.map {
                            row(
                                title: $0.title,
                                url: $0.url,
                                translation: $0.titleTranslation,
                                note: $0.failure
                            )
                        }
                    ))
            }
        }
        return blocks.joined(separator: separator) + "\n"
    }

    private static let separator = "\n\n---\n\n"

    private static func articleBlock(_ item: Article) -> String {
        let decorated = decorateTitle(item.title, translation: item.titleTranslation)
        let title = item.dateKnown ? decorated : "\(decorated)\(L10n.RSS.dateUnknown)"
        var lines = ["## [\(title)](\(item.url))"]
        let reason = singleLine(item.keepReason)
        if !reason.isEmpty { lines.append("> \(reason)") }
        let preview = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = preview.isEmpty ? singleLine(item.summary) : preview
        if !body.isEmpty {
            if !reason.isEmpty { lines.append("") }
            let fence = fenceFor(body)
            lines.append("\(fence)markdown")
            lines.append(contentsOf: body.components(separatedBy: "\n"))
            lines.append(fence)
        }
        return lines.joined(separator: "\n")
    }

    private static func section(header: String, rows: [String]) -> String {
        [header, rows.joined(separator: "\n\n")].joined(separator: "\n\n")
    }

    /// Group filtered entries by reason so equal reasons stay contiguous.
    private static func filteredSection(_ entries: [Filtered]) -> String {
        var order: [String] = []
        var groups: [String: [String]] = [:]
        for entry in entries {
            let key = singleLine(entry.reason)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(
                row(
                    title: entry.title,
                    url: entry.url,
                    translation: entry.titleTranslation,
                    note: ""
                ))
        }
        let blocks = order.map { reason -> String in
            let rows = (groups[reason] ?? []).joined(separator: "\n")
            let hasHeading = !reason.isEmpty
            return hasHeading ? "### \(reason)\n\n\(rows)" : rows
        }
        return section(header: L10n.RSS.digestFilteredHeader, rows: blocks)
    }

    private static func row(
        title: String,
        url: String,
        translation: String,
        note: String
    ) -> String {
        let base = title.isEmpty ? url : title
        let decorated = decorateTitle(base, translation: translation)
        let line = url.isEmpty ? "- \(decorated)" : "- [\(decorated)](\(url))"
        let reason = singleLine(note)
        return reason.isEmpty ? line : "\(line)\n  > \(reason)"
    }

    /// One backtick longer than the longest run in the body, never below three.
    private static func fenceFor(_ text: String) -> String {
        var longest = 0
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            longest = max(longest, trimmed.prefix(while: { $0 == "`" }).count)
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }

    // MARK: - Internal

    private static func openingFence(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let run = trimmed.prefix(while: { $0 == "`" }).count
        guard run >= 3 else { return nil }
        return String(repeating: "`", count: run)
    }

    private static func isFenceClose(_ line: String, marker: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(marker) else { return false }
        return trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isSectionHeader(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == L10n.RSS.digestFilteredHeader
            || trimmed == L10n.RSS.digestFailedHeader
    }

    /// Suffixes written by any supported language; older archives may use a
    /// language other than the current one, so parsing accepts both.
    private static func dateSuffix(in title: String) -> String? {
        let candidates = L10n.allTranslations("rss.date_unknown")
        return candidates.first { !$0.isEmpty && title.hasSuffix($0) }
    }

    private static func linkParts(_ line: String) -> (title: String, url: String)? {
        guard line.hasPrefix("## [") else { return nil }
        let body = line.dropFirst(4)
        guard let close = body.range(of: "](", options: .backwards),
            body.hasSuffix(")")
        else { return nil }
        let title = String(body[body.startIndex..<close.lowerBound])
        let url = String(body[close.upperBound...].dropLast())
        guard !url.isEmpty else { return nil }
        return (title, url)
    }

    /// Collapse line breaks for a single-line field.
    static func singleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// First `limit` characters of the body as Markdown, preserving line structure.
    ///
    /// Closes an open code fence so a truncated preview cannot swallow the rest
    /// of the digest. Adds an ellipsis when text was dropped.
    static func previewMarkdown(_ text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        let normalized =
            text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        var used = 0
        var fenceChar: Character?
        var fenceLength = 0
        var truncated = false
        var started = false

        for raw in normalized.components(separatedBy: "\n") {
            let line = raw.replacingOccurrences(
                of: "\\s+$", with: "", options: .regularExpression
            )
            if !started && line.trimmingCharacters(in: .whitespaces).isEmpty {
                continue
            }
            started = true
            if fenceChar == nil, line.isEmpty, lines.last?.isEmpty == true {
                continue
            }
            let cost = line.count + 1
            if used + cost > limit {
                let remaining = max(0, limit - used)
                if remaining > 0 {
                    let cut = String(line.prefix(remaining))
                    lines.append(cut)
                    used += cut.count
                    if fenceChar == nil, let run = fenceRun(cut) {
                        fenceChar = run.0
                        fenceLength = run.1
                    }
                }
                truncated = true
                break
            }
            lines.append(line)
            used += cost
            if let run = fenceRun(line) {
                if fenceChar == nil {
                    fenceChar = run.0
                    fenceLength = run.1
                } else if run.0 == fenceChar, run.1 >= fenceLength,
                    line.trimmingCharacters(in: .whitespaces)
                        .dropFirst(run.1)
                        .trimmingCharacters(in: .whitespaces).isEmpty
                {
                    fenceChar = nil
                    fenceLength = 0
                }
            }
        }

        if truncated, fenceChar == nil, !lines.isEmpty {
            lines[lines.count - 1] = dropPartialLink(lines[lines.count - 1])
        }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }
        if let fenceChar {
            lines.append(String(repeating: fenceChar, count: fenceLength))
            if truncated { lines.append("…") }
        } else if truncated {
            if lines.isEmpty {
                lines.append("…")
            } else {
                lines[lines.count - 1] += "…"
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    private static func dropPartialLink(_ line: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(!?)\[([^\]]*)\]\([^)]*$"#),
            let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
            let range = Range(match.range, in: line)
        else { return line }
        let isImage = line[range.lowerBound] == "!"
        let label = Range(match.range(at: 2), in: line).map { String(line[$0]) } ?? ""
        let prefix = String(line[..<range.lowerBound])
        return isImage ? prefix : prefix + label
    }

    private static func fenceRun(_ line: String) -> (Character, Int)? {
        let indent = line.prefix(while: { $0 == " " }).count
        guard indent < 4 else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let run = trimmed.prefix(while: { $0 == first })
        guard run.count >= 3 else { return nil }
        return (first, run.count)
    }

    private static func urlsIn(_ text: String) -> [String] {
        let regex = try? NSRegularExpression(
            pattern: #"https?://[^\s"'<>)\]]+"#,
            options: [.caseInsensitive],
        )
        let range = NSRange(text.startIndex..., in: text)
        return (regex?.matches(in: text, range: range) ?? []).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    static func containsCJK(_ text: String) -> Bool {
        TranslationRetryPolicy.containsCJK(text)
    }
}
