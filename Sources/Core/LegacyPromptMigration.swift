import Foundation
import Yams

struct PromptMigrationReport: Equatable {
    var migrated: [String] = []
    var skipped: [String] = []
    var trashed: [String] = []

    var isEmpty: Bool { migrated.isEmpty && skipped.isEmpty && trashed.isEmpty }
}

/// One-time migration of `translation.prompt` and `prompts.templates` into override files.
enum LegacyPromptMigration {
    @discardableResult
    static func migrateIfNeeded(
        configFile: URL = AppPaths.configFile,
        overrideDir: URL = AppPaths.configDir.appendingPathComponent("prompts"),
        catalog: PromptCatalog = .shared,
        trash: ((URL) throws -> Void)? = nil,
        logFile: URL = AppPaths.cacheDir.appendingPathComponent("prompt-migration.log"),
    ) -> PromptMigrationReport {
        var report = PromptMigrationReport()
        guard let text = try? String(contentsOf: configFile, encoding: .utf8),
            var root = (try? Yams.load(yaml: text)) as? [String: Any]
        else { return report }

        let translation = root["translation"] as? [String: Any]
        let prompts = root["prompts"] as? [String: Any]
        let templates = prompts?["templates"] as? [String: Any]
        let hasLegacyKeys = translation?["prompt"] != nil || prompts?["templates"] != nil
        guard hasLegacyKeys else { return report }

        let inlinePrompt = (translation?["prompt"] as? String) ?? ""
        var candidates: [(feature: String, body: String)] = []
        var logs: [String] = []
        if !inlinePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidates.append(("translate", inlinePrompt))
            let target = (translation?["targetLang"] as? String) ?? "auto"
            if target == "auto" {
                logs.append(
                    "warn translate: legacy translation.prompt also applied to auto target; auto now uses translate_auto.md"
                )
            }
        }
        for key in (templates ?? [:]).keys.sorted() {
            guard let body = templates?[key] as? String else { continue }
            let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                logs.append("skip \(key): empty legacy template")
                report.skipped.append(key)
                continue
            }
            if key == "translate"
                && !inlinePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                logs.append("skip translate: shadowed by translation.prompt")
                report.skipped.append("translate")
                continue
            }
            candidates.append((key, body))
        }

        let moveToTrash =
            trash ?? {
                try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
            }
        var canCleanConfig = true
        for (feature, body) in candidates {
            guard let entry = catalog.entry(for: feature) else {
                logs.append("skip \(feature): not in prompt catalog; keeping legacy key")
                report.skipped.append(feature)
                canCleanConfig = false
                continue
            }
            guard body.utf8.count <= PromptCatalog.maxBodyBytes else {
                logs.append("skip \(feature): legacy template exceeds size limit; keeping legacy key")
                report.skipped.append(feature)
                canCleanConfig = false
                continue
            }
            let actual = PromptCatalog.placeholders(in: body)
            if Set(actual) != Set(entry.placeholders) {
                logs.append(
                    "warn \(feature): legacy placeholders \(actual) differ from catalog \(entry.placeholders)"
                )
            }
            let fileEntry = PromptCatalogEntry(
                key: entry.key,
                group: entry.group,
                placeholders: actual,
                jsonKeys: entry.jsonKeys,
                languages: entry.languages
            )
            let content = PromptManager.overrideFileContent(entry: fileEntry, body: body)
            let url = overrideDir.appendingPathComponent("\(feature).md")
            if FileManager.default.fileExists(atPath: url.path) {
                let existing = try? String(contentsOf: url, encoding: .utf8)
                if existing != content {
                    do {
                        try moveToTrash(url)
                        report.trashed.append(feature)
                    } catch {
                        logs.append("skip \(feature): cannot trash existing override: \(error)")
                        report.skipped.append(feature)
                        canCleanConfig = false
                        continue
                    }
                }
            }
            do {
                try FileManager.default.createDirectory(
                    at: overrideDir, withIntermediateDirectories: true
                )
                if (try? String(contentsOf: url, encoding: .utf8)) != content {
                    try content.write(to: url, atomically: true, encoding: .utf8)
                }
                report.migrated.append(feature)
            } catch {
                logs.append("skip \(feature): write override failed: \(error)")
                report.skipped.append(feature)
                canCleanConfig = false
            }
        }

        if canCleanConfig {
            if var section = translation {
                section.removeValue(forKey: "prompt")
                root["translation"] = section
            }
            if var section = prompts {
                section.removeValue(forKey: "templates")
                if section.isEmpty {
                    root.removeValue(forKey: "prompts")
                } else {
                    root["prompts"] = section
                }
            }
            if let yaml = try? Yams.dump(object: root, allowUnicode: true, sortKeys: true) {
                let content = "\(L10n.Config.headerComment)\n\(yaml)"
                do {
                    try ConfigManager.writeWithBackup(content, to: configFile)
                } catch {
                    logs.append("config cleanup write failed: \(error)")
                }
            } else {
                logs.append("config cleanup skipped: YAML dump failed")
            }
        }

        if !logs.isEmpty {
            appendLog(logs, to: logFile)
        }
        if !report.isEmpty {
            debugLog(
                "[PromptMigration] migrated=\(report.migrated) skipped=\(report.skipped) trashed=\(report.trashed)"
            )
        }
        return report
    }

    private static func appendLog(_ lines: [String], to file: URL) {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let entry = lines.map { "[prompt-migration] \($0)\n" }.joined()
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(entry.utf8))
            } else {
                try entry.write(to: file, atomically: true, encoding: .utf8)
            }
        } catch {
            debugLog("[PromptMigration] cannot write log \(file.path): \(error)")
        }
    }
}
