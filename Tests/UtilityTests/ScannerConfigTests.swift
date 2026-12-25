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
    }
}
