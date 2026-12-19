import Foundation
import NaturalLanguage

/// Deterministic language checks that guard translation direction.
enum TextLanguage {
    static func baseCode(_ code: String) -> String {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.split(separator: "-").first.map(String.init) ?? normalized
    }

    static func dominantBaseCode(of text: String, maxChars: Int = 2000) -> String? {
        let sample = String(proseSample(text).prefix(maxChars))
        guard !sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let language = NLLanguageRecognizer.dominantLanguage(for: sample) else { return nil }
        return baseCode(language.rawValue)
    }

    static func isTargetLanguage(_ text: String, target: String) -> Bool {
        let base = baseCode(target)
        guard !base.isEmpty, base != "auto" else { return false }
        if base == "zh" {
            if TranslationRetryPolicy.containsKana(text) { return false }
            return TranslationRetryPolicy.containsCJK(text)
        }
        if base == "ja" {
            return TranslationRetryPolicy.containsKana(text)
        }
        if TranslationRetryPolicy.containsCJK(text) || TranslationRetryPolicy.containsKana(text) {
            return false
        }
        return dominantBaseCode(of: text) == base
    }

    static func isDifferentLanguage(_ text: String, target: String) -> Bool {
        let base = baseCode(target)
        guard !base.isEmpty, base != "auto" else { return false }
        if base == "zh" {
            return !TranslationRetryPolicy.containsCJK(text)
        }
        if base == "ja" {
            return !TranslationRetryPolicy.containsKana(text)
                && !TranslationRetryPolicy.containsCJK(text)
        }
        if TranslationRetryPolicy.containsCJK(text) || TranslationRetryPolicy.containsKana(text) {
            return true
        }
        guard let detected = dominantBaseCode(of: text) else { return false }
        return detected != base
    }

    static func proseSample(_ text: String) -> String {
        var lines: [String] = []
        var fence: String?
        for raw in text.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                if trimmed.hasPrefix(marker) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                continue
            }
            lines.append(raw)
        }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: "https?://\\S+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "`[^`\\n]*`", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[#>*_~|\\[\\]()`]+", with: " ", options: .regularExpression)
    }
}
