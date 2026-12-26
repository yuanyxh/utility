import Darwin
import Foundation

/// Loads `.agent-gateway/config.json` from the project root and hot-reloads it.
final class ScannerConfig {
    private struct GlobRule {
        var regex: NSRegularExpression
        var negated: Bool
    }

    private struct GraphConfig {
        var includes: [String]?
        var excludes: [String]?
        var languages: [String]?
    }

    private struct ProjectInfo {
        var id: String?
        var name: String?
    }

    private struct OwnershipInfo {
        var tenant: String?
        var organization: String?
        var department: String?
        var owner: String?
    }

    private struct MemoryInfo {
        var scope: String?
        var retrievalMode: String?
    }

    private struct LLMInfo {
        var providerProfile: String?
    }

    private struct Config {
        var version: Int?
        var graph: GraphConfig?
        var includes: [String]?
        var excludes: [String]?
        var languages: [String]?
        var project: ProjectInfo?
        var ownership: OwnershipInfo?
        var memory: MemoryInfo?
        var llm: LLMInfo?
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
    private static let languageByExtension: [String: String] = [
        ".py": "python", ".swift": "swift", ".js": "javascript",
        ".jsx": "javascript", ".mjs": "javascript", ".cjs": "javascript",
        ".vue": "vue", ".ts": "typescript", ".tsx": "typescript",
        ".java": "java", ".kt": "kotlin", ".kts": "kotlin",
        ".m": "objc", ".h": "objc",
    ]

    private let projectPath: String
    private let configPath: String
    private let stateDir: String
    private let relativeStatePrefix: String?
    private var stamp: FileStamp?
    private var config = Config()
    private(set) var resolvedIncludes: [String] = ScannerConfig.defaultIncludes
    private(set) var resolvedExcludes: [String] = []
    private(set) var resolvedLanguages: Set<String> = []
    private(set) var projectID = ""
    private(set) var projectName = ""
    private(set) var tenant = ""
    private(set) var organization = ""
    private(set) var department = ""
    private(set) var owner = ""
    private(set) var memoryScope = "personal"
    private(set) var retrievalMode = "personal"
    private(set) var llmProviderProfile = ""
    private var includeRules: [GlobRule] = []
    private var excludeRules: [GlobRule] = []
    private let lock = NSLock()

    init(projectPath: String) {
        self.projectPath = projectPath
        let resolved = Self.resolveStateDir()
        stateDir = resolved
        let expanded = (resolved as NSString).expandingTildeInPath
        let statePath: String
        if (expanded as NSString).isAbsolutePath {
            statePath = expanded
        } else {
            statePath = (projectPath as NSString).appendingPathComponent(expanded)
        }
        let fixedConfigDir = (projectPath as NSString)
            .appendingPathComponent(GatewayGraphProtocol.stateDir)
        configPath = (fixedConfigDir as NSString)
            .appendingPathComponent(GatewayGraphProtocol.projectConfigFile)
        let rootPrefix = (projectPath as NSString).standardizingPath
        let normalizedState = (statePath as NSString).standardizingPath
        if normalizedState.hasPrefix(rootPrefix + "/") {
            relativeStatePrefix = String(normalizedState.dropFirst(rootPrefix.count + 1))
        } else if (expanded as NSString).isAbsolutePath {
            relativeStatePrefix = nil
        } else {
            relativeStatePrefix = expanded.trimmingCharacters(
                in: CharacterSet(charactersIn: "/"))
        }
        resolvedExcludes = Self.defaultExcludes(stateDir: resolved)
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
        let isV2 = (config.version ?? 1) >= 2
        let project = isV2 ? config.project : nil
        projectID = Self.displayText(project?.id)
        projectName = Self.displayText(project?.name)
        let ownership = isV2 ? config.ownership : nil
        tenant = Self.displayText(ownership?.tenant)
        organization = Self.displayText(ownership?.organization)
        department = Self.displayText(ownership?.department)
        owner = Self.displayText(ownership?.owner)
        let configuredScope =
            isV2
            ? config.memory?.scope?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            : ""
        memoryScope = configuredScope.isEmpty ? "personal" : configuredScope
        let configuredMode =
            isV2
            ? config.memory?.retrievalMode?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? ""
            : ""
        retrievalMode =
            ["personal", "authorized", "global"].contains(configuredMode)
            ? configuredMode : "personal"
        llmProviderProfile = Self.displayText(isV2 ? config.llm?.providerProfile : nil)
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
            resolvedExcludes = hasConfig ? [] : Self.defaultExcludes(stateDir: stateDir)
        }
        let configuredLanguages =
            graph != nil ? (graph?.languages ?? []) : (config.languages ?? [])
        resolvedLanguages = Set(
            configuredLanguages.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }.filter { !$0.isEmpty })
        includeRules = Self.compileRules(resolvedIncludes)
        excludeRules = Self.compileRules(resolvedExcludes)
    }

    private static func defaultExcludes(stateDir: String) -> [String] {
        var rules = [
            ".build/**", "build/**", "dist/**", "DerivedData/**",
            "node_modules/**", "coverage/**", "__pycache__/**",
            "**/*.app/**", ".git/**",
        ]
        if !(stateDir as NSString).isAbsolutePath {
            let normalized = stateDir.trimmingCharacters(
                in: CharacterSet(charactersIn: "/"))
            if !normalized.isEmpty { rules.append("\(normalized)/**") }
        }
        rules.append(contentsOf: ["Pods/**", ".venv/**"])
        return rules
    }

    private static func resolveStateDir() -> String {
        let env = (ProcessInfo.processInfo.environment["GATEWAY_PROJECT_DIR"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !env.isEmpty { return env }
        return gatewayConfigStateDir() ?? GatewayGraphProtocol.stateDir
    }

    private static func gatewayConfigStateDir() -> String? {
        let env = (ProcessInfo.processInfo.environment[GatewayConfigSchema.configEnv] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url =
            env.isEmpty
            ? GatewayConfigWriter.fileURL
            : URL(fileURLWithPath: (env as NSString).expandingTildeInPath)
        guard let text = try? String(contentsOf: url, encoding: .utf8),
            let root = try? ConfigValue.loadJSONOrYAML(text),
            case .object(let map) = root,
            case .object(let graph)? = map["graph"],
            case .string(let raw)? = graph["stateDir"]
        else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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

    private static func string(_ value: ConfigValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        return text
    }

    private static func strings(_ value: ConfigValue?) -> [String]? {
        guard case .array(let items)? = value else { return nil }
        return items.compactMap { item in
            guard case .string(let text) = item else { return nil }
            return text
        }
    }

    private static func integer(_ value: ConfigValue?) -> Int? {
        if case .int(let number)? = value { return number }
        if case .double(let number)? = value, number.rounded() == number {
            return Int(number)
        }
        return nil
    }

    private static func readConfig(_ path: String) -> Config? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let text = String(data: data, encoding: .utf8),
            let value = try? ConfigValue.loadJSONOrYAML(text),
            case .object(let root) = value
        else { return nil }
        var config = Config()
        config.version = integer(root["version"])
        if case .object(let graph)? = root["graph"] {
            config.graph = GraphConfig(
                includes: strings(graph["includes"]),
                excludes: strings(graph["excludes"]),
                languages: strings(graph["languages"]),
            )
        }
        config.includes = strings(root["includes"])
        config.excludes = strings(root["excludes"])
        config.languages = strings(root["languages"])
        if case .object(let project)? = root["project"] {
            config.project = ProjectInfo(
                id: string(project["id"]), name: string(project["name"]))
        }
        if case .object(let ownership)? = root["ownership"] {
            config.ownership = OwnershipInfo(
                tenant: string(ownership["tenant"]),
                organization: string(ownership["organization"]),
                department: string(ownership["department"]),
                owner: string(ownership["owner"]),
            )
        }
        if case .object(let memory)? = root["memory"] {
            config.memory = MemoryInfo(
                scope: string(memory["scope"]),
                retrievalMode: string(memory["retrievalMode"]),
            )
        }
        if case .object(let llm)? = root["llm"] {
            config.llm = LLMInfo(providerProfile: string(llm["providerProfile"]))
        }
        if (config.version ?? 1) >= 2,
            let raw = config.memory?.scope?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty, !isValidScopeID(raw)
        {
            return nil
        }
        return config
    }

    private static func isValidScopeID(_ value: String) -> Bool {
        guard value.count <= 192 else { return false }
        return value.range(
            of: "^[A-Za-z0-9][A-Za-z0-9._:-]{0,191}$", options: .regularExpression
        ) != nil
    }

    private static func displayText(_ raw: String?, limit: Int = 64) -> String {
        guard let raw else { return "" }
        let noControls = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        }
        let collapsed =
            String(noControls)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("@") { return "" }
        let lowered = trimmed.lowercased()
        let secretMarkers = [
            "sk-", "bearer ", "api_key", "apikey", "password", "secret", "token",
        ]
        if secretMarkers.contains(where: { lowered.contains($0) }) { return "" }
        return String(trimmed.prefix(limit))
    }

    /// Ownership and provider reference shown in workspace rows; never secrets.
    var projectSummary: String {
        lock.lock()
        defer { lock.unlock() }
        refreshIfNeeded()
        var parts: [String] = []
        if !tenant.isEmpty { parts.append(tenant) }
        if !organization.isEmpty, organization != tenant { parts.append(organization) }
        if !department.isEmpty { parts.append(department) }
        if !owner.isEmpty { parts.append(owner) }
        if !llmProviderProfile.isEmpty { parts.append("llm:\(llmProviderProfile)") }
        return parts.joined(separator: " · ")
    }

    /// True when a relative path falls inside this project's gateway state dir.
    func isProjectStatePath(_ path: String) -> Bool {
        guard let prefix = relativeStatePrefix, !prefix.isEmpty else { return false }
        return path == prefix || path.hasPrefix(prefix + "/")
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
        if Self.decision(excludeRules, path, matches: matches) { return false }
        guard Self.decision(includeRules, path, matches: matches) else {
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

    private static func decision(
        _ rules: [GlobRule], _ path: String, matches: (NSRegularExpression, String) -> Bool
    ) -> Bool {
        var result = false
        for rule in rules where matches(rule.regex, path) {
            result = !rule.negated
        }
        return result
    }

    private static func compileRules(_ patterns: [String]) -> [GlobRule] {
        patterns.compactMap { pattern in
            var body = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            var negated = false
            if body.hasPrefix("!") {
                negated = true
                body.removeFirst()
            } else if body.hasPrefix("\\!") {
                body.removeFirst()
            }
            guard !body.isEmpty else { return nil }
            if body.hasSuffix("/") { body += "**" }
            guard let regex = try? NSRegularExpression(pattern: globToRegex(body))
            else { return nil }
            return GlobRule(regex: regex, negated: negated)
        }
    }

    private static func globToRegex(_ pattern: String) -> String {
        let anchored = pattern.contains("/")
        var out = anchored ? "^" : "^(?:.*/)?"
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
            } else if char == "\\", index + 1 < chars.count {
                index += 1
                out += NSRegularExpression.escapedPattern(for: String(chars[index]))
            } else if char == "[" {
                var cursor = index + 1
                var cls = ""
                if cursor < chars.count, chars[cursor] == "!" || chars[cursor] == "^" {
                    cls += "^"
                    cursor += 1
                }
                if cursor < chars.count, chars[cursor] == "]" {
                    cls += "\\]"
                    cursor += 1
                }
                while cursor < chars.count, chars[cursor] != "]" {
                    let item = chars[cursor]
                    if item == "\\" || item == "[" {
                        cls += "\\" + String(item)
                    } else {
                        cls += String(item)
                    }
                    cursor += 1
                }
                if cursor < chars.count, !cls.isEmpty, cls != "^" {
                    out += "[" + cls + "]"
                    index = cursor + 1
                    continue
                }
                out += "\\["
            } else {
                out += NSRegularExpression.escapedPattern(for: String(char))
            }
            index += 1
        }
        return out + "$"
    }
}
