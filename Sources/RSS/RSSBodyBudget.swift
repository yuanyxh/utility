import Foundation

/// Fits a fetched article body into a per-article budget through staged degradation.
enum RSSBodyBudget {
    static let minBodyChars = 200
    static let headingExcerptChars = 200

    static func exceedsLimit(_ text: String, limit: Int) -> Bool {
        limit > 0 && normalize(text).count > limit
    }

    static func fit(
        _ text: String,
        limit: Int,
        headingChars: Int = headingExcerptChars,
        keepLinks: Bool = false
    ) -> String {
        let normalized = normalize(text)
        guard limit > 0 else { return normalized }
        if normalized.count <= limit { return normalized }

        let compacted = compact(normalized)
        if compacted.count <= limit { return compacted }

        let stripped = stripMarkdown(compacted, keepLinks: keepLinks)
        if stripped.count <= limit { return stripped }

        let outline = headingOutline(stripped, headingChars: max(1, headingChars))
        if !outline.isEmpty, outline.count <= limit { return outline }

        return headMiddleTail(stripped, limit: limit)
    }

    static func compact(_ text: String) -> String {
        var lines: [String] = []
        var previousBlank = false
        for raw in normalize(text).components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(
                of: #"[ \t]{2,}"#, with: " ", options: .regularExpression
            )
            let blank = line.isEmpty
            if blank && previousBlank { continue }
            lines.append(line)
            previousBlank = blank
        }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    static func stripMarkdown(_ text: String, keepLinks: Bool = false) -> String {
        var kept: [String] = []
        var fence: String?
        for line in normalize(text).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                if trimmed.hasPrefix(marker) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(while: { $0 == "`" || $0 == "~" }))
                continue
            }
            var cleaned = line
            if !keepLinks {
                cleaned = cleaned.replacingOccurrences(
                    of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression
                )
                cleaned = cleaned.replacingOccurrences(
                    of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression
                )
                cleaned = cleaned.replacingOccurrences(
                    of: #"<https?://[^>]+>"#, with: "", options: .regularExpression
                )
            }
            cleaned = cleaned.replacingOccurrences(
                of: #"</?[a-zA-Z][^>\n]*>"#, with: "", options: .regularExpression
            )
            kept.append(cleaned)
        }
        return compact(kept.joined(separator: "\n"))
    }

    static func headingOutline(_ text: String, headingChars: Int) -> String {
        let lines = text.components(separatedBy: "\n")
        var sections: [String] = []
        var index = 0
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard
                trimmed.range(
                    of: #"^#{1,6}\s+\S"#, options: .regularExpression
                ) != nil
            else {
                index += 1
                continue
            }
            var body = ""
            index += 1
            while index < lines.count {
                let next = lines[index].trimmingCharacters(in: .whitespaces)
                if next.range(of: #"^#{1,6}\s+\S"#, options: .regularExpression) != nil {
                    break
                }
                if !next.isEmpty {
                    body += body.isEmpty ? next : " \(next)"
                }
                index += 1
            }
            let excerpt = String(body.prefix(headingChars))
            sections.append(excerpt.isEmpty ? trimmed : "\(trimmed)\n\(excerpt)")
        }
        return sections.joined(separator: "\n\n")
    }

    static func headMiddleTail(_ text: String, limit: Int) -> String {
        let chars = Array(text)
        let total = chars.count
        guard limit > 0 else { return "" }
        if total <= limit { return text }
        let sample = L10n.RSS.bodyOmitted(count: total)
        let separator = "\n\n"
        let overhead = sample.count * 2 + separator.count * 4
        let usable = limit - overhead
        if usable < 30 {
            return String(chars.prefix(limit))
        }
        let headCount = max(1, Int(Double(usable) * 0.4))
        let midCount = max(0, Int(Double(usable) * 0.25))
        let tailCount = max(1, usable - headCount - midCount)
        let headEnd = min(total, headCount)
        let tailStart = max(headEnd, total - tailCount)
        var midStart = max(headEnd, (total - midCount) / 2)
        var midEnd = min(tailStart, midStart + midCount)
        if midEnd <= midStart {
            midStart = headEnd
            midEnd = min(tailStart, headEnd + midCount)
        }
        let head = String(chars[0..<headEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = String(chars[tailStart..<total]).trimmingCharacters(in: .whitespacesAndNewlines)
        let middle =
            midEnd > midStart
            ? String(chars[midStart..<midEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let firstOmitted = max(0, midStart - headEnd)
        if middle.isEmpty {
            let omitted = max(0, total - head.count - tail.count)
            let result =
                "\(head)\(separator)\(L10n.RSS.bodyOmitted(count: omitted))\(separator)\(tail)"
            return result.count <= limit ? result : String(chars.prefix(limit))
        }
        let secondOmitted = max(0, tailStart - midEnd)
        let result =
            "\(head)\(separator)\(L10n.RSS.bodyOmitted(count: firstOmitted))"
            + "\(separator)\(middle)\(separator)\(L10n.RSS.bodyOmitted(count: secondOmitted))"
            + "\(separator)\(tail)"
        if result.count <= limit { return result }
        return String(chars.prefix(limit))
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
