import Foundation

/// Decides when an auto-target result is a failure worth one retry.
enum TranslationRetryPolicy {
    /// Empty output, or output identical to a translatable input.
    static func shouldRetry(input: String, output: String) -> Bool {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return !isPreservable(input)
        }
        guard normalize(output) == normalize(input) else { return false }
        return !isPreservable(input)
    }

    /// Fixed target for the retry: Chinese goes to the other side, the rest goes to Chinese.
    static func fallbackTarget(for input: String, firstLang: String, secondLang: String) -> String {
        let firstIsChinese = firstLang.hasPrefix("zh")
        let secondIsChinese = secondLang.hasPrefix("zh")
        let chineseSide = firstIsChinese ? firstLang : (secondIsChinese ? secondLang : nil)
        let otherSide = firstIsChinese ? secondLang : firstLang
        guard let chineseSide else { return firstLang }
        if containsKana(input) { return chineseSide }
        if containsCJK(input) { return otherSide }
        return chineseSide
    }

    /// Inputs whose unchanged output is correct: code, URLs, numbers, single acronyms.
    static func isPreservable(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if trimmed.contains("://") || trimmed.lowercased().hasPrefix("www.") { return true }
        if trimmed.contains("```") { return true }
        if trimmed.contains(where: { "{};=<>".contains($0) }) { return true }
        if !trimmed.contains(where: { $0.isLetter || isCJK($0) }) { return true }
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
        if tokens.count == 1, let token = tokens.first,
            token.count <= 6,
            token.unicodeScalars.allSatisfy({ $0.isASCII }),
            token.contains(where: { $0.isLetter }),
            token.uppercased() == String(token)
        {
            return true
        }
        return false
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
        }
    }

    static func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
    }

    private static func normalize(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func isCJK(_ character: Character) -> Bool {
        character.unicodeScalars.contains {
            (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
        }
    }
}
