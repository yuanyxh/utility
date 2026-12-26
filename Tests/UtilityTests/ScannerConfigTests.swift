import Foundation
import XCTest

@testable import utility

final class ScannerConfigTests: XCTestCase {
    private func makeProject(_ payload: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("scanner-\(UUID().uuidString)", isDirectory: true)
        let state = root.appendingPathComponent(GatewayGraphProtocol.stateDir)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try Data(payload.utf8).write(
            to: state.appendingPathComponent(GatewayGraphProtocol.projectConfigFile))
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    func testGraphV2FieldsDriveFiltering() throws {
        let root = try makeProject(
            """
            {"version":2,"graph":{"includes":["src/**"],"excludes":["**/*.gen.py"],"languages":["python"]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertTrue(config.shouldInclude("src/app.py"))
        XCTAssertFalse(config.shouldInclude("src/web.ts"))
        XCTAssertFalse(config.shouldInclude("src/app.gen.py"))
        XCTAssertFalse(config.shouldInclude("tests/app.py"))
        XCTAssertEqual(config.resolvedLanguages, ["python"])
    }

    func testV1TopLevelIsIgnored() throws {
        let root = try makeProject(
            """
            {"includes":["src/**"],"excludes":["**/*.gen.py"],"languages":["python"]}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectID, "")
        XCTAssertEqual(config.memoryScope, "personal")
        XCTAssertEqual(config.retrievalMode, "personal")
        XCTAssertTrue(config.resolvedLanguages.isEmpty)
        XCTAssertTrue(config.shouldInclude("tests/app.py"))
    }

    func testV2ProjectOwnership() throws {
        let root = try makeProject(
            """
            {"version":2,"project":{"id":"p1","name":"Demo"},"ownership":{"tenant":"acme","organization":"Acme","department":"platform","owner":"alice"},"memory":{"scope":"department:platform","retrievalMode":"authorized"},"graph":{"includes":["src/**"],"languages":["Python"]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectID, "p1")
        XCTAssertEqual(config.projectName, "Demo")
        XCTAssertEqual(config.tenant, "acme")
        XCTAssertEqual(config.organization, "Acme")
        XCTAssertEqual(config.department, "platform")
        XCTAssertEqual(config.owner, "alice")
        XCTAssertEqual(config.memoryScope, "department:platform")
        XCTAssertEqual(config.retrievalMode, "authorized")
        XCTAssertEqual(
            config.projectSummary,
            "acme · Acme · platform · alice")
        XCTAssertEqual(config.resolvedLanguages, ["python"])
    }

    func testInvalidScopeFallsBackToDefaults() throws {
        let root = try makeProject(
            """
            {"version":2,"project":{"id":"p1"},"memory":{"scope":"bad scope/x"},"graph":{"includes":["src/**"]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectID, "")
        XCTAssertEqual(config.memoryScope, "personal")
        XCTAssertTrue(config.shouldInclude("src/app.py"))
    }

    func testV1IgnoresV2Sections() throws {
        let root = try makeProject(
            """
            {"version":1,"ownership":{"tenant":"acme","owner":"alice"},"memory":{"scope":"department:platform","retrievalMode":"global"}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectSummary, "")
        XCTAssertEqual(config.memoryScope, "personal")
        XCTAssertEqual(config.retrievalMode, "personal")
    }

    func testV2LanguageWhitespaceIsTrimmed() throws {
        let root = try makeProject(
            """
            {"version":2,"graph":{"includes":["src/**"],"languages":[" Python "]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.resolvedLanguages, ["python"])
        XCTAssertTrue(config.shouldInclude("src/app.py"))
    }

    func testProjectConfigReadsOnlyFixedDeclarationDir() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("scanner-\(UUID().uuidString)", isDirectory: true)
        let fixed = root.appendingPathComponent(GatewayGraphProtocol.stateDir)
        let custom = root.appendingPathComponent("custom-state")
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fixed, withIntermediateDirectories: true)
        try Data("{\"version\":2,\"graph\":{\"includes\":[\"src/**\"]},\"project\":{\"id\":\"p1\"}}".utf8)
            .write(to: fixed.appendingPathComponent(GatewayGraphProtocol.projectConfigFile))
        try Data("{\"version\":2,\"project\":{\"id\":\"ignored\"}}".utf8)
            .write(to: custom.appendingPathComponent(GatewayGraphProtocol.projectConfigFile))
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectID, "p1")
        XCTAssertFalse(config.shouldInclude("custom-state/graph.sqlite"))
    }

    func testProjectSummarySanitizesSensitiveValues() throws {
        let root = try makeProject(
            """
            {"version":2,"ownership":{"tenant":"acme","organization":"a@b.com","owner":"token-user","department":"platform"}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectSummary, "acme · platform")
    }

    func testGlobGitignoreSemantics() throws {
        let root = try makeProject(
            """
            {"version":2,"graph":{"includes":["src/","*.py"],"excludes":["src/**","!src/keep.py","build/[ab]*.py"]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertFalse(config.shouldInclude("src/app.py"))
        XCTAssertTrue(config.shouldInclude("src/keep.py"))
        XCTAssertFalse(config.shouldInclude("build/a1.py"))
        XCTAssertTrue(config.shouldInclude("lib/mod.py"))
    }

    func testNonStringLanguagesIgnoreInvalidItems() throws {
        let root = try makeProject(
            """
            {"version":2,"graph":{"includes":["src/**"],"languages":["python",123,null]}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.resolvedLanguages, ["python"])
        XCTAssertTrue(config.shouldInclude("src/app.py"))
        XCTAssertFalse(config.shouldInclude("src/app.ts"))
    }
}
