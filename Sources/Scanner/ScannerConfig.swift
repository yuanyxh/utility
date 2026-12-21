import Foundation

/// Loads `.agent-gateway/config.json` from the project root.
final class ScannerConfig {
    struct Config: Codable {
        var includes: [String]?
        var excludes: [String]?
    }

    let config: Config
    let projectPath: String

    /// `includes` defaults to common source extensions.
    let resolvedIncludes: [String]
    /// `excludes` defaults to build/cache dirs.
    let resolvedExcludes: [String]
    private let includeRegexes: [NSRegularExpression]
    private let excludeRegexes: [NSRegularExpression]

    init(projectPath: String) {
        self.projectPath = projectPath
        let statePath = (projectPath as NSString)
            .appendingPathComponent(GatewayGraphProtocol.stateDir)
        let configPath = (statePath as NSString)
            .appendingPathComponent(GatewayGraphProtocol.projectConfigFile)

        if let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
            let decoded = try? JSONDecoder().decode(Config.self, from: data)
        {
            config = decoded
        } else {
            config = Config()
        }

        resolvedIncludes =
            config.includes ?? [
                "**/*.swift", "**/*.ts", "**/*.tsx", "**/*.js",
                "**/*.jsx", "**/*.vue", "**/*.mjs", "**/*.cjs",
                "**/*.py",
                "**/*.java", "**/*.kt", "**/*.kts", "**/*.m", "**/*.h",
            ]
        resolvedExcludes =
            config.excludes ?? [
                ".build/**", "build/**", "dist/**", "DerivedData/**",
                "node_modules/**", "coverage/**", "__pycache__/**",
                "**/*.app/**", ".git/**", "\(GatewayGraphProtocol.stateDir)/**",
                "Pods/**", ".venv/**",
            ]
        includeRegexes = resolvedIncludes.compactMap {
            try? NSRegularExpression(pattern: Self.globToRegex($0))
        }
        excludeRegexes = resolvedExcludes.compactMap {
            try? NSRegularExpression(pattern: Self.globToRegex($0))
        }
    }

    /// Directory names pruned before traversal. Only VCS metadata is pruned;
    /// build outputs are excluded at file level by `resolvedExcludes` so the
    /// file tree can still show them.
    static let skippedDirNames: Set<String> = PathRules.skippedDirNames

    /// Returns true if a file with the given relative path should be processed.
    func shouldInclude(_ path: String) -> Bool {
        if containsSkippedDir(path) { return false }
        if excludeRegexes.contains(where: { matches($0, path) }) { return false }
        return includeRegexes.contains(where: { matches($0, path) })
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
