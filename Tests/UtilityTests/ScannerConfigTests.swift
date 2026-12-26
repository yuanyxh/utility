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

    func testV1TopLevelMatchesV2() throws {
        let v1Root = try makeProject(
            """
            {"includes":["src/**"],"excludes":["**/*.gen.py"],"languages":["python"]}
            """)
        let v2Root = try makeProject(
            """
            {"version":2,"graph":{"includes":["src/**"],"excludes":["**/*.gen.py"],"languages":["python"]}}
            """)
        let v1 = ScannerConfig(projectPath: v1Root.path)
        let v2 = ScannerConfig(projectPath: v2Root.path)
        for path in ["src/app.py", "src/web.ts", "src/app.gen.py", "tests/app.py"] {
            XCTAssertEqual(v1.shouldInclude(path), v2.shouldInclude(path), path)
        }
        XCTAssertEqual(v1.projectID, "")
        XCTAssertEqual(v1.llmProviderProfile, "")
        XCTAssertEqual(v1.memoryScope, "personal")
        XCTAssertEqual(v1.retrievalMode, "personal")
    }

    func testV2ProjectOwnershipAndProviderProfile() throws {
        let root = try makeProject(
            """
            {"version":2,"project":{"id":"p1","name":"Demo"},"ownership":{"tenant":"acme","organization":"Acme","department":"platform","owner":"alice"},"memory":{"scope":"department:platform","retrievalMode":"authorized"},"llm":{"providerProfile":"corp","apiKey":"sk-secret"},"graph":{"includes":["src/**"],"languages":["Python"]}}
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
        XCTAssertEqual(config.llmProviderProfile, "corp")
        XCTAssertEqual(
            config.projectSummary,
            "acme · Acme · platform · alice · llm:corp")
        XCTAssertFalse(config.projectSummary.contains("sk-secret"))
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

    func testV1IgnoresV2SectionsAndGlobMatchesNested() throws {
        let root = try makeProject(
            """
            {"version":1,"includes":["*.py"],"ownership":{"tenant":"acme","owner":"alice"},"memory":{"scope":"department:platform","retrievalMode":"global"},"llm":{"providerProfile":"corp"}}
            """)
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectSummary, "")
        XCTAssertEqual(config.memoryScope, "personal")
        XCTAssertEqual(config.retrievalMode, "personal")
        XCTAssertEqual(config.llmProviderProfile, "")
        XCTAssertTrue(config.shouldInclude("src/app.py"))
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

    func testProjectConfigIsFixedWhileStateDirFollowsGatewayConfigAndEnv() throws {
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
        let gatewayConfig = root.appendingPathComponent("gateway.yaml")
        try Data("graph:\n  stateDir: custom-state\n".utf8).write(to: gatewayConfig)
        let key = GatewayConfigSchema.configEnv
        let previous = getenv(key).map { String(cString: $0) }
        setenv(key, gatewayConfig.path, 1)
        addTeardownBlock {
            if let previous { setenv(key, previous, 1) } else { unsetenv(key) }
            try? FileManager.default.removeItem(at: root)
        }
        let config = ScannerConfig(projectPath: root.path)
        XCTAssertEqual(config.projectID, "p1")
        XCTAssertTrue(config.isProjectStatePath("custom-state/config.json"))
        XCTAssertFalse(config.shouldInclude("custom-state/graph.sqlite"))
    }

    func testProjectSummarySanitizesSensitiveValues() throws {
        let root = try makeProject(
            """
            {"version":2,"ownership":{"tenant":"acme","organization":"a@b.com","owner":"token-user","department":"platform"},"llm":{"providerProfile":"sk-secret"}}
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
