import XCTest

@testable import utility

final class PromptCatalogTests: XCTestCase {
    func testCatalogLoadsAllPromptsGroupedByKnownGroups() {
        let catalog = PromptCatalog.shared
        XCTAssertFalse(catalog.entries.isEmpty)
        XCTAssertEqual(catalog.entries.count, Set(catalog.entries.map(\.key)).count)
        XCTAssertFalse(PromptCatalog.knownGroups.isEmpty)
        XCTAssertEqual(PromptCatalog.knownGroups, PromptGroupsGenerated.groups)
        XCTAssertEqual(PromptCatalog.knownGroups.map(\.id), PromptGroupsGenerated.groups.map(\.id))
        let buckets = catalog.groupedEntries
        XCTAssertEqual(buckets.map(\.group), PromptCatalog.knownGroups)
        XCTAssertEqual(
            catalog.entry(for: "translate")?.placeholders, ["source", "target"]
        )
        let rssKeys = Set(
            catalog.groupedEntries.first(where: { $0.group.id == "rss" })?.entries.map(\.key) ?? []
        )
        XCTAssertTrue(rssKeys.isSuperset(of: ["rss_digest", "rss_summary", "rss_titles"]))
    }

    func testComposeUserPromptFoldsSystemIntoSingleUserMessage() {
        XCTAssertEqual(
            PromptManager.composeUserPrompt(system: " rules \n", content: "hello"),
            "---system_prompts\nrules\n---system_prompts\n\n---content\nhello\n---content"
        )
        XCTAssertEqual(PromptManager.composeUserPrompt(system: nil, content: "hello"), "hello")
        XCTAssertEqual(PromptManager.composeUserPrompt(system: "  ", content: "hello"), "hello")
    }

    func testValidationReportsEmptyPlaceholdersAndJSONKeys() {
        let entry = PromptCatalogEntry(
            key: "demo",
            group: "translation",
            placeholders: ["source", "target"],
            jsonKeys: ["result"],
            languages: ["zh-Hans"]
        )
        let catalog = PromptCatalog(entries: [entry])

        let emptyIssues = catalog.validate(feature: "demo", body: "  ")
        XCTAssertTrue(emptyIssues.contains(.empty))
        XCTAssertTrue(emptyIssues.contains(.missingPlaceholder("source")))
        XCTAssertTrue(emptyIssues.contains(.missingPlaceholder("target")))
        XCTAssertTrue(emptyIssues.contains(.missingJSONKey("result")))

        let missingKey = catalog.validate(
            feature: "demo", body: "{source} -> {target}"
        )
        XCTAssertEqual(missingKey, [.missingJSONKey("result")])

        let extra = catalog.validate(
            feature: "demo", body: "{source} {target} {unknown} \"result\""
        )
        XCTAssertEqual(extra, [.undeclaredPlaceholder("unknown")])

        XCTAssertEqual(
            catalog.validate(
                feature: "demo", body: "{source} {target} \"result\""
            ),
            []
        )
        XCTAssertEqual(
            catalog.validate(feature: "missing", body: "x"),
            [.unknownFeature("missing")]
        )
    }

    func testSaveAndRemoveOverrideRoundtrip() throws {
        let configDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("prompt-override-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }

        let body = "custom translate {source} -> {target}\n"
        let url = try PromptManager.shared.saveOverride(
            feature: "translate", body: body, in: configDir
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(PromptManager.shared.overrideBody(for: "translate", in: configDir), body)

        let raw = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(raw.contains("group: translation"))
        XCTAssertNotNil(PromptManager.parseTemplate(raw, feature: "translate", path: url.path))

        let trashDir = configDir.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        var trashed: [URL] = []
        let removed = try PromptManager.shared.removeOverride(
            feature: "translate",
            in: configDir,
            trash: {
                trashed.append($0)
                try FileManager.default.moveItem(at: $0, to: trashDir.appendingPathComponent($0.lastPathComponent))
            }
        )
        XCTAssertTrue(removed)
        XCTAssertEqual(trashed, [url])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(
            try PromptManager.shared.removeOverride(feature: "translate", in: configDir)
        )
    }

    func testSaveOverrideRejectsContractViolation() throws {
        let configDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("prompt-invalid-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }

        XCTAssertThrowsError(
            try PromptManager.shared.saveOverride(
                feature: "translate", body: "only {source}", in: configDir
            )
        ) { error in
            guard case PromptManager.SaveError.invalid(let issues) = error else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertTrue(issues.contains(.missingPlaceholder("target")))
        }
    }

    @MainActor
    func testDraftStoreBlocksSaveWhenOverrideFileIsInvalid() throws {
        let configDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("prompt-invalid-file-\(UUID().uuidString)", isDirectory: true)
        let trashDir = configDir.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }
        let overrides = configDir.appendingPathComponent("prompts")
        try FileManager.default.createDirectory(at: overrides, withIntermediateDirectories: true)
        let file = overrides.appendingPathComponent("translate.md")
        try "not a valid template".write(to: file, atomically: true, encoding: .utf8)

        let store = PromptDraftStore(
            configDir: configDir,
            trash: { url in
                try FileManager.default.moveItem(
                    at: url,
                    to: trashDir.appendingPathComponent(url.lastPathComponent)
                )
            }
        )
        let item = try XCTUnwrap(store.item(for: "translate"))
        XCTAssertTrue(item.fileInvalid)
        XCTAssertFalse(store.validateAll().isEmpty)

        store.restoreDefault(for: "translate")
        XCTAssertTrue(store.validateAll().isEmpty)
        let result = store.applyChanges()
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(result.removed, ["translate"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    @MainActor
    func testDraftStoreApplyChangesSavesRestoresAndFlagsGateway() throws {
        let configDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("prompt-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }

        let trashDir = configDir.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        let store = PromptDraftStore(
            configDir: configDir,
            trash: { url in
                try FileManager.default.moveItem(
                    at: url,
                    to: trashDir.appendingPathComponent(url.lastPathComponent)
                )
            }
        )
        XCTAssertEqual(store.items.count, PromptCatalog.shared.entries.count)
        let translate = try XCTUnwrap(store.item(for: "translate"))
        XCTAssertFalse(translate.draft.isEmpty)
        XCTAssertFalse(translate.draft.hasPrefix("---\n"))

        store.setDraft("override {source} -> {target}", for: "translate")
        XCTAssertFalse(try XCTUnwrap(store.item(for: "translate")).issues.contains(.missingPlaceholder("source")))
        store.setDraft("broken", for: "translate")
        XCTAssertFalse(store.validateAll().isEmpty)
        store.setDraft("override {source} -> {target}", for: "translate")

        let aggregate = try XCTUnwrap(store.item(for: "aggregate"))
        store.setDraft(aggregate.builtin + "\nExtra instruction", for: "aggregate")
        let result = store.applyChanges()
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.saved.sorted(), ["aggregate", "translate"])
        XCTAssertTrue(result.gatewayTouched)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: PromptManager.shared.overrideFileURL(for: "translate", in: configDir).path
            )
        )

        store.restoreDefault(for: "translate")
        let restored = store.applyChanges()
        XCTAssertTrue(restored.errors.isEmpty, "\(restored.errors)")
        XCTAssertEqual(restored.removed, ["translate"])
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: PromptManager.shared.overrideFileURL(for: "translate", in: configDir).path
            )
        )
    }
}
