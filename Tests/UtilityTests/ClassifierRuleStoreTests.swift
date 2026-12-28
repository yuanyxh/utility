import XCTest

@testable import utility

@MainActor
final class ClassifierRuleStoreTests: XCTestCase {
    private func makeConfigDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("classifier-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testAddValidateSaveAndDeleteRoundTrip() throws {
        let configDir = try makeConfigDir()
        let trashDir = configDir.appendingPathComponent("trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }
        let store = ClassifierRuleStore(
            configDir: configDir,
            validator: { staging in
                let policyDir = staging.appendingPathComponent("policy")
                let files =
                    (try? FileManager.default.contentsOfDirectory(
                        at: policyDir, includingPropertiesForKeys: nil,
                    )) ?? []
                let yamlFiles = files.filter { $0.pathExtension == "yaml" }
                let valid =
                    !yamlFiles.isEmpty
                    && yamlFiles.allSatisfy { url in
                        let text = try? String(contentsOf: url, encoding: .utf8)
                        return text?.contains("version: 1") == true
                    }
                guard valid
                else {
                    return ClassifierValidationResult(
                        status: .invalid, summary: "", message: "policy file invalid", files: [],
                    )
                }
                return ClassifierValidationResult(
                    status: .valid,
                    summary: "rules=14 shapes=7 providers=1",
                    message: "",
                    files: ["defaults/policy/05-block.yaml", "user/policy/custom.yaml"],
                )
            },
            trash: { url in
                try FileManager.default.moveItem(
                    at: url,
                    to: trashDir.appendingPathComponent(url.lastPathComponent),
                )
            },
        )
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: configDir.appendingPathComponent("classifier").path,
            )
        )

        store.addFile(kind: .policy)
        let first = try XCTUnwrap(store.items(for: .policy).first)
        XCTAssertEqual(first.relativePath, "policy/custom.yaml")
        XCTAssertFalse(first.existsOnDisk)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: store.url(for: first.relativePath).path,
            )
        )

        XCTAssertEqual(store.validateAll(), [])
        guard case .result(let valid) = store.validation else {
            return XCTFail("expected valid result")
        }
        XCTAssertEqual(valid.status, .valid)
        XCTAssertEqual(valid.summary, "rules=14 shapes=7 providers=1")

        store.setDraft("version: 1\nrules: []\n# custom\n", for: first.id)
        XCTAssertEqual(store.validation, .idle)
        XCTAssertEqual(store.validateAll(), [])
        let saved = store.applyChanges()
        XCTAssertEqual(saved.errors, [])
        XCTAssertEqual(saved.saved, ["policy/custom.yaml"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: store.url(for: first.relativePath).path,
            )
        )
        XCTAssertTrue(try XCTUnwrap(store.item(for: first.id)).existsOnDisk)

        store.addFile(kind: .policy)
        let secondPath = "policy/custom-2.yaml"
        XCTAssertNotNil(store.item(for: secondPath))
        store.setDraft("not valid", for: secondPath)
        let failures = store.validateAll()
        XCTAssertEqual(failures, ["policy file invalid"])
        guard case .result(let invalid) = store.validation else {
            return XCTFail("expected invalid result")
        }
        XCTAssertEqual(invalid.status, .invalid)

        store.setDraft("version: 1\nrules: []\n", for: secondPath)
        XCTAssertTrue(store.validateAll().isEmpty)
        store.removeItem(id: first.id)
        XCTAssertTrue(try XCTUnwrap(store.item(for: first.id)).removeOnSave)
        XCTAssertTrue(store.validateAll().isEmpty)
        let deletion = store.applyChanges()
        XCTAssertEqual(deletion.errors, [])
        XCTAssertEqual(deletion.removed, ["policy/custom.yaml"])
        XCTAssertNil(store.item(for: first.id))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: store.url(for: first.relativePath).path,
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: trashDir.appendingPathComponent("custom.yaml").path,
            )
        )
    }

    func testValidationUsesStagingDirectoryWithoutTouchingUserDirectory() throws {
        let configDir = try makeConfigDir()
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }
        let realClassifier = configDir.appendingPathComponent("classifier", isDirectory: true)
        let store = ClassifierRuleStore(
            configDir: configDir,
            validator: { staging in
                let file = staging.appendingPathComponent("policy/custom.yaml")
                guard let text = try? String(contentsOf: file, encoding: .utf8),
                    text.contains("draft-marker")
                else {
                    return ClassifierValidationResult(
                        status: .invalid, summary: "", message: "staged draft missing", files: [],
                    )
                }
                if FileManager.default.fileExists(
                    atPath: realClassifier.appendingPathComponent("policy/custom.yaml").path,
                ) {
                    return ClassifierValidationResult(
                        status: .invalid, summary: "", message: "wrote to user directory", files: [],
                    )
                }
                return ClassifierValidationResult(
                    status: .valid, summary: "rules=14", message: "", files: [],
                )
            },
            trash: { try FileManager.default.removeItem(at: $0) },
        )
        store.addFile(kind: .commands)
        let item = try XCTUnwrap(store.items(for: .commands).first)
        XCTAssertEqual(item.relativePath, "commands/custom-command.yaml")
        store.setDraft(
            "command: custom-command\nclassification: UNKNOWN\nstrict: true\n# draft-marker\n",
            for: item.id,
        )
        // The validator above looks for policy/custom.yaml, so add one with markers.
        store.addFile(kind: .policy)
        let policy = try XCTUnwrap(store.items(for: .policy).first)
        store.setDraft(
            "version: 1\nrules: []\n# draft-marker\n",
            for: policy.id,
        )
        XCTAssertEqual(store.validateAll(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: realClassifier.path))
    }

    func testUnreadableFileBlocksValidationAndIsPreserved() throws {
        let configDir = try makeConfigDir()
        defer { try? FileManager.default.trashItem(at: configDir, resultingItemURL: nil) }
        let policyDir = configDir.appendingPathComponent("classifier/policy", isDirectory: true)
        try FileManager.default.createDirectory(at: policyDir, withIntermediateDirectories: true)
        let file = policyDir.appendingPathComponent("bad.yaml")
        let bytes = Data([0xFF, 0xFE, 0x00])
        try bytes.write(to: file)

        let store = ClassifierRuleStore(
            configDir: configDir,
            validator: { _ in
                ClassifierValidationResult(
                    status: .valid, summary: "unexpected", message: "", files: [],
                )
            },
            trash: { try FileManager.default.removeItem(at: $0) },
        )
        let item = try XCTUnwrap(store.item(for: "policy/bad.yaml"))
        XCTAssertTrue(item.unreadable)
        let errors = store.validateAll()
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors[0].contains("policy/bad.yaml"))
        guard case .result(let invalid) = store.validation else {
            return XCTFail("expected invalid result")
        }
        XCTAssertEqual(invalid.status, .invalid)
        let result = store.applyChanges()
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertTrue(result.saved.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testCLIValidationOutputParsing() {
        let ok = ClassifierCLIValidator.parse(
            exitCode: 0,
            output: """
                ok  policy_version=abc123
                rules=14 shapes=7 providers=1
                  defaults/policy/05-block.yaml
                  user/policy/custom.yaml
                """,
            timedOut: false,
        )
        XCTAssertEqual(ok.status, .valid)
        XCTAssertEqual(ok.summary, "rules=14 shapes=7 providers=1")
        XCTAssertEqual(
            ok.files,
            ["defaults/policy/05-block.yaml", "user/policy/custom.yaml"],
        )

        let invalid = ClassifierCLIValidator.parse(
            exitCode: 1,
            output: "invalid: user/policy/custom.yaml: unknown top-level key(s): foo\n",
            timedOut: false,
        )
        XCTAssertEqual(invalid.status, .invalid)
        XCTAssertEqual(
            invalid.message,
            "user/policy/custom.yaml: unknown top-level key(s): foo",
        )

        let unavailable = ClassifierCLIValidator.parse(
            exitCode: 1,
            output: "Traceback (most recent call last):\nModuleNotFoundError: No module named 'agent_gateway'\n",
            timedOut: false,
        )
        XCTAssertEqual(unavailable.status, .unavailable)

        let timedOut = ClassifierCLIValidator.parse(exitCode: -1, output: "", timedOut: true)
        XCTAssertEqual(timedOut.status, .unavailable)
    }
}
