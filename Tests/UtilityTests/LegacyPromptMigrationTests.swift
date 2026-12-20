import XCTest
import Yams

@testable import utility

final class LegacyPromptMigrationTests: XCTestCase {
    private var root: URL!
    private var configFile: URL!
    private var overrideDir: URL!
    private var trashDir: URL!
    private var logFile: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("prompt-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        configFile = root.appendingPathComponent("config.yaml")
        overrideDir = root.appendingPathComponent("prompts")
        trashDir = root.appendingPathComponent("trash")
        logFile = root.appendingPathComponent("prompt-migration.log")
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.trashItem(at: root, resultingItemURL: nil)
    }

    private func trash(_ url: URL) throws {
        let destination = trashDir.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.trashItem(at: destination, resultingItemURL: nil)
        }
        try FileManager.default.moveItem(at: url, to: destination)
    }

    private func migrate(catalog: PromptCatalog = .shared) -> PromptMigrationReport {
        LegacyPromptMigration.migrateIfNeeded(
            configFile: configFile,
            overrideDir: overrideDir,
            catalog: catalog,
            trash: trash,
            logFile: logFile,
        )
    }

    private func writeConfig(_ text: String) throws {
        try text.write(to: configFile, atomically: true, encoding: .utf8)
    }

    private func loadRoot() throws -> [String: Any] {
        let text = try String(contentsOf: configFile, encoding: .utf8)
        return try XCTUnwrap(Yams.load(yaml: text) as? [String: Any])
    }

    func testMigratesLegacyPromptsAndRemovesKeys() throws {
        try writeConfig(
            """
            translation:
              hotkey: option+d
              prompt: 'legacy {source} -> {target}'
            prompts:
              templates:
                translate_auto: 'auto {first} {second}'
            """
        )

        let report = migrate()
        XCTAssertEqual(report.migrated.sorted(), ["translate", "translate_auto"])
        XCTAssertTrue(report.skipped.isEmpty)

        let translateURL = overrideDir.appendingPathComponent("translate.md")
        let autoURL = overrideDir.appendingPathComponent("translate_auto.md")
        XCTAssertEqual(
            PromptManager.shared.overrideBody(for: "translate", in: root),
            "legacy {source} -> {target}"
        )
        XCTAssertEqual(
            PromptManager.shared.overrideBody(for: "translate_auto", in: root),
            "auto {first} {second}"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: translateURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: autoURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: configFile.path + ".bak"))

        let rootMap = try loadRoot()
        let translation = rootMap["translation"] as? [String: Any]
        XCTAssertEqual(translation?["hotkey"] as? String, "option+d")
        XCTAssertNil(translation?["prompt"])
        XCTAssertNil(rootMap["prompts"])
        let log = try String(contentsOf: logFile, encoding: .utf8)
        XCTAssertTrue(log.contains("warn translate"), log)

        XCTAssertTrue(migrate().isEmpty)
    }

    func testExistingOverrideMovesToTrashBeforeWriting() throws {
        try FileManager.default.createDirectory(at: overrideDir, withIntermediateDirectories: true)
        let existing = overrideDir.appendingPathComponent("translate.md")
        try "old override".write(to: existing, atomically: true, encoding: .utf8)
        try writeConfig(
            """
            translation:
              prompt: 'new {source} {target}'
            """
        )

        let report = migrate()
        XCTAssertEqual(report.trashed, ["translate"])
        XCTAssertEqual(report.migrated, ["translate"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: trashDir.appendingPathComponent("translate.md").path
            )
        )
        XCTAssertEqual(
            PromptManager.shared.overrideBody(for: "translate", in: root),
            "new {source} {target}"
        )
    }

    func testLegacyPromptWithoutPlaceholdersIsMigrated() throws {
        try writeConfig(
            """
            prompts:
              templates:
                translate: 'no placeholders here'
            """
        )

        let report = migrate()
        XCTAssertEqual(report.migrated, ["translate"])
        XCTAssertTrue(report.skipped.isEmpty)
        XCTAssertEqual(
            PromptManager.shared.overrideBody(for: "translate", in: root),
            "no placeholders here"
        )
        let log = try String(contentsOf: logFile, encoding: .utf8)
        XCTAssertTrue(log.contains("warn translate"), log)
        let rootMap = try loadRoot()
        XCTAssertNil(rootMap["prompts"])
    }

    func testMissingCatalogKeepsLegacyConfigKeys() throws {
        try writeConfig(
            """
            translation:
              prompt: 'legacy {source}'
            prompts:
              templates:
                translate_auto: 'auto {first} {second}'
            """
        )
        let emptyCatalog = PromptCatalog(entries: [])
        let report = migrate(catalog: emptyCatalog)
        XCTAssertEqual(report.skipped.sorted(), ["translate", "translate_auto"])
        XCTAssertTrue(report.migrated.isEmpty)
        let rootMap = try loadRoot()
        let translation = rootMap["translation"] as? [String: Any]
        XCTAssertEqual(translation?["prompt"] as? String, "legacy {source}")
        let prompts = rootMap["prompts"] as? [String: Any]
        let templates = prompts?["templates"] as? [String: Any]
        XCTAssertEqual(templates?["translate_auto"] as? String, "auto {first} {second}")
    }
}
