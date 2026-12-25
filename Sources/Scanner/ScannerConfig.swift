import Darwin
import Foundation

/// Loads `.agent-gateway/config.json` from the project root and hot-reloads it.
final class ScannerConfig {
    struct GraphConfig: Codable {
        var includes: [String]?
        var excludes: [String]?
        var languages: [String]?
    }

    struct Config: Codable {
        var version: Int?
        var graph: GraphConfig?
        var includes: [String]?
        var excludes: [String]?
        var languages: [String]?
    }

    private struct FileStamp: Equatable {
        var mtime: Int64
        var size: Int64
        var inode: UInt64
    }

    private static let defaultIncludes = [
        "**/*.swift", "**/*.ts", "**/*.tsx", "**/*.js",
        "**/*.jsx", "**/*.vue", "**/*.mjs", "**/*.cjs",
        "**/*.py",
        "**/*.java", "**/*.kt", "**/*.kts", "**/*.m", "**/*.h",
    ]
    private static let defaultExcludes = [
        ".build/**", "build/**", "dist/**", "DerivedData/**",
        "node_modules/**", "coverage/**", "__pycache__/**",
        "**/*.app/**", ".git/**", "\(GatewayGraphProtocol.stateDir)/**",
        "Pods/**", ".venv/**",
    ]
    private static let languageByExtension: [String: String] = [
        ".py": "python", ".swift": "swift", ".js": "javascript",
        ".jsx": "javascript", ".mjs": "javascript", ".cjs": "javascript",
        ".vue": "vue", ".ts": "typescript", ".tsx": "typescript",
        ".java": "java", ".kt": "kotlin", ".kts": "kotlin",
        ".m": "objc", ".h": "objc",
    ]

    private let projectPath: String
    private let configPath: String
    private var stamp: FileStamp?
    private(set) var config = Config()
    private(set) var resolvedIncludes: [String] = ScannerConfig.defaultIncludes
    private(set) var resolvedExcludes: [String] = ScannerConfig.defaultExcludes
    private(set) var resolvedLanguages: Set<String> = []
    private var includeRegexes: [NSRegularExpression] = []
    private var excludeRegexes: [NSRegularExpression] = []
    private let lock = NSLock()

    init(projectPath: String) {
        self.projectPath = projectPath
        let statePath = (projectPath as NSString)
            .appendingPathComponent(GatewayGraphProtocol.stateDir)
        configPath = (statePath as NSString)
            .appendingPathComponent(GatewayGraphProtocol.projectConfigFile)
        reload(force: true)
    }

    /// Re-reads the config when its stat fingerprint changed.
    private func refreshIfNeeded() {
        reload(force: false)
    }

    private func reload(force: Bool) {
        let current = Self.fileStamp(configPath)
        guard force || current != stamp else { return }
        stamp = current
        let decoded = Self.readConfig(configPath)
        config = decoded ?? Config()
        let graph = config.graph
        let hasConfig = decoded != nil
        let configuredIncludes = graph != nil ? graph?.includes : config.includes
        resolvedIncludes =
            configuredIncludes?.isEmpty == false
            ? configuredIncludes! : Self.defaultIncludes
        let configuredExcludes = graph != nil ? graph?.excludes : config.excludes
        if let configuredExcludes {
            resolvedExcludes = configuredExcludes
        } else {
            resolvedExcludes = hasConfig ? [] : Self.defaultExcludes
        }
        let configuredLanguages =
            graph != nil ? (graph?.languages ?? []) : (config.languages ?? [])
        resolvedLanguages = Set(
            configuredLanguages.map { $0.lowercased() }.filter { !$0.isEmpty })
        includeRegexes = resolvedIncludes.compactMap {
            try? NSRegularExpression(pattern: Self.globToRegex($0))
        }
        excludeRegexes = resolvedExcludes.compactMap {
            try? NSRegularExpression(pattern: Self.globToRegex($0))
        }
    }

    private static func fileStamp(_ path: String) -> FileStamp? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileStamp(
            mtime: Int64(info.st_mtimespec.tv_sec) * 1_000_000_000
                + Int64(info.st_mtimespec.tv_nsec),
            size: Int64(info.st_size),
            inode: UInt64(info.st_ino),
        )
    }

    private static func readConfig(_ path: String) -> Config? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return nil
        }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    /// Directory names pruned before traversal. Only VCS metadata is pruned;
    /// build outputs are excluded at file level by `resolvedExcludes` so the
    /// file tree can still show them.
    static let skippedDirNames: Set<String> = PathRules.skippedDirNames

    /// Returns true if a file with the given relative path should be processed.
    func shouldInclude(_ path: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        refreshIfNeeded()
        if containsSkippedDir(path) { return false }
        if excludeRegexes.contains(where: { matches($0, path) }) { return false }
        guard includeRegexes.contains(where: { matches($0, path) }) else {
            return false
        }
        if resolvedLanguages.isEmpty { return true }
        let ext = "." + (path as NSString).pathExtension.lowercased()
        guard let language = Self.languageByExtension[ext] else { return false }
        return resolvedLanguages.contains(language)
    }

    /// True when any path segment hits the skip list.
    ///
    /// File events carry only their own path (`isDir` false); without checking
    /// ancestor directories, nested files would bypass the directory-level skip.
    private func containsSkippedDir(_ path: String) -> Bool {
        PathRules.containsSkippedDir(path)
    }

    /// Returns true if a directory name is a known build/cache dir to skip.
    func shouldSkipDirectory(_ name: String) -> Bool {
        PathRules.shouldSkip(name: name)
    }

    private func matches(_ regex: NSRegularExpression, _ path: String) -> Bool {
        regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
    }

    private static func globToRegex(_ pattern: String) -> String {
        var out = "^"
        let chars = Array(pattern)
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "*" {
                if index + 1 < chars.count, chars[index + 1] == "*" {
                    index += 2
                    if index < chars.count, chars[index] == "/" {
                        out += "(?:.*/)?"
                        index += 1
                    } else {
                        out += ".*"
                    }
                    continue
                }
                out += "[^/]*"
            } else if char == "?" {
                out += "[^/]"
            } else {
                out += NSRegularExpression.escapedPattern(for: String(char))
            }
            index += 1
        }
        return out + "$"
    }
}
