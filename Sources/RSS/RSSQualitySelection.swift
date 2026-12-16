import Foundation

enum RSSQualityOutcome: Equatable {
    case keep
    case filter(reason: String)
}

enum RSSQualitySelection {
    private static let excludedCategories: Set<String> = ["media", "document"]

    static func excludedCategory(_ result: QualityScoreResult?) -> String? {
        guard let result, result.ok else { return nil }
        let value = (result.category ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return excludedCategories.contains(value) ? value : nil
    }

    static func outcome(
        result: QualityScoreResult?,
        threshold: Int,
        onError: String,
        fallbackReason: String
    ) -> RSSQualityOutcome {
        let limit = Double(clampedThreshold(threshold))
        if let result, result.ok, let score = result.score {
            if score >= limit { return .keep }
            let reason =
                (result.reasons ?? [])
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
