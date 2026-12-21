import Foundation

enum RSSQualityOutcome: Equatable {
    case keep
    case filter(reason: String)
}

enum RSSQualitySelection {
    private static let excludedCategories: Set<String> = Set(
        GatewayQualityContract.contents.filter { $0 != "text" }
    )

    static func excludedCategory(_ result: QualityScoreResult?) -> String? {
        guard let result, result.ok else { return nil }
        let value = (result.category ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return excludedCategories.contains(value) ? value : nil
    }

    static func excludedCategoryReason(_ category: String) -> String {
        switch category {
        case "media": L10n.RSS.filterMedia
        case "document": L10n.RSS.filterDocument
        default: L10n.RSS.filterOther
        }
    }

    static func normalizedFilterTypes(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let collapsed = item.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !collapsed.isEmpty, seen.insert(collapsed).inserted else { continue }
            result.append(collapsed)
        }
        return result
    }

    static func hardType(
        _ result: QualityScoreResult?,
        configured: [String]
    ) -> String? {
        guard let result, result.ok, !configured.isEmpty, let types = result.types else {
            return nil
        }
        let keys = Set(configured.map(normalizeType).filter { !$0.isEmpty })
        guard !keys.isEmpty else { return nil }
        for raw in types where keys.contains(normalizeType(raw)) {
            let key = normalizeType(raw)
            return configured.first { normalizeType($0) == key } ?? raw
        }
        return nil
    }

    static func signalReason(_ result: QualityScoreResult?) -> String? {
        guard let result, result.ok else { return nil }
        let signals = result.signals ?? []
        if signals.contains("too_short") { return L10n.RSS.filterTooShort }
        if signals.contains("reference_like") { return L10n.RSS.filterReferenceLike }
        if signals.contains("little_prose") { return L10n.RSS.filterLittleProse }
        if signals.contains("non_article_form") { return L10n.RSS.filterNonArticle }
        if signals.contains("gate_incomplete") { return L10n.RSS.filterGateIncomplete }
        return nil
    }

    private static func normalizeType(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    static func outcome(
        result: QualityScoreResult?,
        threshold: Int,
        onError: String,
        fallbackReason: String,
        deduction: String? = nil
    ) -> RSSQualityOutcome {
        let limit = Double(clampedThreshold(threshold))
        if let result, result.ok, let score = result.score {
            if score >= limit { return .keep }
            let primary = deduction ?? result.deduction ?? ""
            let candidates = [primary] + (result.reasons ?? [])
            let reason =
                candidates
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? fallbackReason
            return .filter(reason: reason)
        }
        if onError.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "filter" {
            return .keep
        }
        return .filter(reason: fallbackReason)
    }

    static func clampedThreshold(_ value: Int) -> Int {
        max(0, min(100, value))
    }

    static func clampedBatchSize(_ value: Int) -> Int {
        max(1, min(50, value))
    }

    static func clampedMaxChars(_ value: Int) -> Int {
        max(500, min(60000, value))
    }

    static func clampedTimeout(_ value: Int) -> Int {
        max(10, min(600, value))
    }

    static func clampedMaxItems(_ value: Int) -> Int {
        max(0, min(1000, value))
    }

    static func chunkRanges(count: Int, size: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let step = max(1, size)
        return stride(from: 0, to: count, by: step).map { start in
            start..<min(start + step, count)
        }
    }
}
