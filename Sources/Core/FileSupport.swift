import CryptoKit
import Foundation

enum FileSupport {
    static func relativePath(of url: URL, root: URL) -> String {
        let path = url.standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard path.hasPrefix(prefix) else { return url.lastPathComponent }
        return String(path.dropFirst(prefix.count))
    }

    static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func stats(of url: URL) -> (files: Int, bytes: Int) {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values?.isDirectory != true {
            return (1, values?.fileSize ?? 0)
        }
        var files = 0
        var bytes = 0
        let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [],
            errorHandler: { _, _ in true },
        )
        while let child = enumerator?.nextObject() as? URL {
            guard
                let childValues = try? child.resourceValues(forKeys: [
                    .isRegularFileKey, .fileSizeKey,
                ]),
                childValues.isRegularFile == true
            else { continue }
            files += 1
            bytes += childValues.fileSize ?? 0
        }
        return (files, bytes)
    }
}

enum PromptPlaceholders {
    static let regex = try? NSRegularExpression(
        pattern: #"\{([a-zA-Z_][a-zA-Z0-9_]*)\}"#
    )

    static func parse(in text: String) -> [String] {
        guard let regex else { return [] }
        let ns = text as NSString
        var seen: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 1))
            if !seen.contains(name) { seen.append(name) }
        }
        return seen
    }
}
