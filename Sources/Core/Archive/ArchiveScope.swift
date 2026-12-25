import Foundation

extension ArchiveScope {
    /// Scopes that make sense for the current configuration, in stable display order.
    static func available(
        in config: AppConfig,
        configDir: URL,
        fileManager: FileManager = .default,
    ) -> [ArchiveScope] {
        allCases.filter { scope in
            switch scope {
            case .terminal:
                config.terminal.enabled
            case .usage:
                usageFilesExist(configDir: configDir, fileManager: fileManager)
            case .config, .memory, .local, .notes:
                true
            }
        }
    }

    /// Everything available except the large usage databases.
    static func defaultSelection(
        in config: AppConfig,
        configDir: URL,
        fileManager: FileManager = .default,
    ) -> Set<ArchiveScope> {
        Set(available(in: config, configDir: configDir, fileManager: fileManager))
            .subtracting([.usage])
    }

    /// Files owned by this scope, with their archive-relative destinations.
    func members(
        config: AppConfig,
        configDir: URL,
        fileManager: FileManager = .default,
    ) -> [ArchiveMember] {
        var result: [ArchiveMember] = []
        func append(_ name: String, as archivePath: String, kind: ArchiveMemberKind) {
            let url = configDir.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { return }
            result.append(ArchiveMember(archivePath: archivePath, sourceURL: url, kind: kind))
        }

        switch self {
        case .config:
            append("config.yaml", as: "config/config.yaml", kind: .copy)
            append(GatewayConfigWriter.fileName, as: GatewayConfigWriter.archivePath, kind: .copy)
            append("projects.json", as: "config/projects.json", kind: .copy)
            append(
                GatewayDataContract.retrievalThresholds,
                as: "config/\(GatewayDataContract.retrievalThresholds)",
                kind: .copy,
            )
            let prompts = configDir.appendingPathComponent("prompts")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: prompts.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            {
                result.append(
                    ArchiveMember(
                        archivePath: "config/prompts",
                        sourceURL: prompts,
                        kind: .directory,
                    )
                )
            }
        case .memory:
            append(
                GatewayDataContract.memoryGraphDB,
                as: "data/\(GatewayDataContract.memoryGraphDB)",
                kind: .sqliteBackup,
            )
            append(
                GatewaySummarizeContract.coldSyncDB,
                as: "data/\(GatewaySummarizeContract.coldSyncDB)",
                kind: .sqliteBackup,
            )
            append(
                GatewaySummarizeContract.lastRunFile,
                as: "data/\(GatewaySummarizeContract.lastRunFile)",
                kind: .copy,
            )
            append(
                GatewayDataContract.consolidationState,
                as: "data/\(GatewayDataContract.consolidationState)",
                kind: .copy,
            )
            append("data/memory_sync.sqlite", as: "data/memory_sync.sqlite", kind: .sqliteBackup)
            append(
                "data/scheduler_state.sqlite",
                as: "data/scheduler_state.sqlite",
                kind: .sqliteBackup
            )
            for url in Self.cleanupFiles(configDir: configDir, fileManager: fileManager) {
                result.append(
                    ArchiveMember(
                        archivePath: "data/\(url.lastPathComponent)",
                        sourceURL: url,
                        kind: .copy,
                    )
                )
            }
            let qdrant = Self.qdrantRoot(config: config, configDir: configDir)
            var qdrantIsDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: qdrant.path, isDirectory: &qdrantIsDirectory),
                qdrantIsDirectory.boolValue
            {
                let relative = GatewayMemoryContract.snapshotDir
                result.append(
                    ArchiveMember(
                        archivePath: "data/\(relative)",
                        sourceURL: qdrant,
                        kind: .memorySnapshot,
                    )
                )
            }
        case .local:
            append("data.sqlite", as: "data/data.sqlite", kind: .sqliteBackup)
        case .terminal:
            append(
                "terminal-sessions.json",
                as: "data/terminal-sessions.json",
                kind: .copy,
            )
            append("workspaces.json", as: "data/workspaces.json", kind: .copy)
        case .usage:
            append(
                GatewayDataContract.tokenUsageDB,
                as: "data/\(GatewayDataContract.tokenUsageDB)",
                kind: .sqliteBackup,
            )
            append(
                GatewayDataContract.toolOutputDB,
                as: "data/\(GatewayDataContract.toolOutputDB)",
                kind: .sqliteBackup,
            )
        case .notes:
            break
        }
        return result
    }

    /// Notes, liked cards and RSS output; nested directories are packaged once.
    static func resolveExternalDirs(config: AppConfig, configDir: URL) -> [ExternalPath] {
        let notes = notesRoot(config: config, configDir: configDir)
        var result = [ExternalPath(role: .notes, root: notes)]

        let rss = rssRoot(config: config, notesRoot: notes)
        if !isContained(rss, in: notes) {
            result.append(ExternalPath(role: .rss, root: rss))
        }
        return result
    }

    private static func usageFilesExist(configDir: URL, fileManager: FileManager) -> Bool {
        let names = [
            GatewayDataContract.tokenUsageDB,
            GatewayDataContract.toolOutputDB,
        ]
        return names.contains {
            fileManager.fileExists(atPath: configDir.appendingPathComponent($0).path)
        }
    }

    private static func cleanupFiles(configDir: URL, fileManager: FileManager) -> [URL] {
        let contents =
            (try? fileManager.contentsOfDirectory(
                at: configDir,
                includingPropertiesForKeys: nil,
            )) ?? []
        return contents.filter {
            let name = $0.lastPathComponent
            return name.hasPrefix("memory-cleanup-") && name.hasSuffix(".json")
        }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Qdrant root: configured `mcp.qdrantPath`, else `<configDir>/data/qdrant`.
    static func qdrantRoot(config: AppConfig, configDir: URL) -> URL {
        expand(config.mcp?.qdrantPath)
            ?? configDir.appendingPathComponent("data/qdrant", isDirectory: true)
    }

    private static func notesRoot(config: AppConfig, configDir: URL) -> URL {
        expand(config.mcp?.knowledgeBasePath)
            ?? configDir.appendingPathComponent("notes", isDirectory: true)
    }

    private static func rssRoot(config: AppConfig, notesRoot: URL) -> URL {
        expand(config.rss.daily.outputDir)
            ?? notesRoot.appendingPathComponent("RSS", isDirectory: true)
    }

    private static func expand(_ raw: String?) -> URL? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
    }

    private static func isContained(_ child: URL, in parent: URL) -> Bool {
        let childPath = child.standardizedFileURL.path
        let parentPath = parent.standardizedFileURL.path
        if childPath == parentPath { return true }
        return childPath.hasPrefix(parentPath.hasSuffix("/") ? parentPath : parentPath + "/")
    }
}
