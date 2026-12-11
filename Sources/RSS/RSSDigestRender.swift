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

    /// Dedup key: strip query/fragment and trailing slash.
    static func normalizeURL(_ url: String) -> String {
        var value = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = value.range(of: "[?#].*$", options: .regularExpression) {
            value.removeSubrange(range)
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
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
    /// New-format articles keep reason and preview in one blockquote split by
    /// `---`; legacy archives have a single blockquote line and parse as summary.
    static func parseArticles(_ text: String) -> [Article] {
        var result: [Article] = []
        var current: Article?
        var quoteLines: [String] = []

        func flushQuote() {
            guard var article = current, !quoteLines.isEmpty else {
                quoteLines.removeAll()
                return
            }
            if let separator = quoteLines.firstIndex(of: "---") {
                article.keepReason = quoteLines[..<separator]
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                article.preview = quoteLines[(separator + 1)...]
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                article.summary =
                    quoteLines
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            current = article
            quoteLines.removeAll()
        }

        for line in text.components(separatedBy: "\n") {
            if var parsed = linkParts(line) {
                flushQuote()
                if let current { result.append(current) }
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
        flushQuote()
        if let current { result.append(current) }
        return result
    }

    /// Re-parse the filtered section so a re-run keeps earlier filter reasons.
    static func parseFiltered(_ text: String) -> [Filtered] {
        let header = L10n.RSS.digestFilteredHeader
        let regex = try? NSRegularExpression(
            pattern: #"^- (?:\[(.*?)\]\((\S+?)\)|(.+?)) — \[(.*?)\] ?(.*)$"#
        )
        var inSection = false
        var result: [Filtered] = []
        for line in text.components(separatedBy: "\n") {
            if line == header {
                inSection = true
                continue
            }
            guard inSection else { continue }
            if line.hasPrefix("## ") { break }
            guard line.hasPrefix("- "), let regex else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range) else { continue }
            func group(_ index: Int) -> String {
                Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
            }
            let title = group(1).isEmpty ? group(3) : group(1)
            result.append(
                Filtered(
                    title: title,
                    url: group(2),
                    feed: group(4),
                    reason: group(5)
                ))
        }
        return result
    }

    static func render(
        day: String,
        articles: [Article],
        filtered: [Filtered],
        fetchFailure: (failed: Int, total: Int)? = nil,
    ) -> String {
        var lines = [L10n.RSS.digestTitle(day: day), ""]
        if let fetchFailure {
            lines.append(
                L10n.RSS.digestFetchFailed(failed: fetchFailure.failed, total: fetchFailure.total)
            )
            lines.append("")
        }
        if articles.isEmpty {
            lines.append(L10n.RSS.digestEmpty)
            lines.append("")
        }
        for item in articles {
            let decorated = decorateTitle(item.title, translation: item.titleTranslation)
            let title = item.dateKnown ? decorated : "\(decorated)\(L10n.RSS.dateUnknown)"
            lines.append(contentsOf: ["---", "", "## [\(title)](\(item.url))"])
            let reason = String(singleLine(item.keepReason).prefix(50))
            let preview = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
            if reason.isEmpty && preview.isEmpty {
                let legacy = summaryLine(item.summary)
                if !legacy.isEmpty {
                    lines.append(contentsOf: ["", "> \(legacy)", ""])
                }
            } else {
                if !reason.isEmpty {
                    lines.append("> \(reason)")
                }
                lines.append(">")
                lines.append("> ---")
                if !preview.isEmpty {
                    lines.append(">")
                    for line in preview.components(separatedBy: "\n") {
                        lines.append(line.isEmpty ? ">" : "> \(line)")
                    }
                }
                lines.append("")
            }
        }
        if !articles.isEmpty {
            lines.append(contentsOf: ["---", ""])
        }
        if !filtered.isEmpty {
            lines.append(contentsOf: [L10n.RSS.digestFilteredHeader, ""])
            for item in filtered {
                let base = item.title.isEmpty ? item.url : item.title
                let title = decorateTitle(base, translation: item.titleTranslation)
                let prefix = item.url.isEmpty ? "- \(title)" : "- [\(title)](\(item.url))"
                lines.append("\(prefix) — [\(item.feed)] \(singleLine(item.reason))")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    // MARK: - Internal

    /// Suffixes written by any supported language; older archives may use a
    /// language other than the current one, so parsing accepts both.
    private static func dateSuffix(in title: String) -> String? {
        let candidates = [L10n.RSS.dateUnknown, " (date unknown)", "（日期未知）"]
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

    /// Legacy summaries stay on one line so old archives round-trip unchanged.
    private static func summaryLine(_ text: String) -> String {
        singleLine(text)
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
        let regex = try? NSRegularExpression(pattern: #"https?://[^\s"'<>)\]]+"#)
        let range = NSRange(text.startIndex..., in: text)
        return (regex?.matches(in: text, range: range) ?? []).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FA5).contains($0.value) }
    }
}
