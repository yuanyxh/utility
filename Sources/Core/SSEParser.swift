import Foundation

/// Standalone SSE (Server-Sent Events) parser
/// Parses `data: {...}` frames line by line, extracts content deltas, and invokes callbacks
public final class SSEParser {
    private var buffer = Data()
    private var finished = false

    public init() {}

    /// Feeds one streaming chunk; incomplete lines stay buffered until a newline arrives.
    public func feed(
        _ data: Data,
        onToken: @escaping (String) -> Void,
        onComplete: @escaping () -> Void,
    ) {
        guard !finished else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if process(lineData, onToken: onToken, onComplete: onComplete) { return }
        }
    }

    /// Processes any unterminated final line at end of stream.
    public func flush(
        onToken: @escaping (String) -> Void,
        onComplete: @escaping () -> Void,
    ) {
        guard !finished, !buffer.isEmpty else { return }
        let lineData = buffer
        buffer = Data()
        _ = process(lineData, onToken: onToken, onComplete: onComplete)
    }

    private func process(
        _ lineData: Data,
        onToken: @escaping (String) -> Void,
        onComplete: @escaping () -> Void,
    ) -> Bool {
        guard let line = String(data: lineData, encoding: .utf8) else { return false }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return false }
        let jsonStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        if jsonStr == "[DONE]" {
            finished = true
            buffer = Data()
            onComplete()
            return true
        }
        guard let data = jsonStr.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let delta = choices.first?["delta"] as? [String: Any],
            let content = delta["content"] as? String,
            !content.isEmpty
        else { return false }
        onToken(content)
        return false
    }
}
