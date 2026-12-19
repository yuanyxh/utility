import XCTest
@testable import utility

final class SetupProbeTests: XCTestCase {
    func testEmbedderDirectoryMatchesConfiguredModel() throws {
        let cache = FileManager.default.temporaryDirectory
            .appendingPathComponent("fastembed-\(UUID().uuidString)", isDirectory: true)
        let alias = cache.appendingPathComponent("models--sample-org--sample-model")
        try FileManager.default.createDirectory(at: alias, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: cache, resultingItemURL: nil) }

        var config = AppConfig()
        config.mcp = MCPConfig()
        config.mcp?.fastembedCacheDir = cache.path
        config.mcp?.embedderModel = "sample-org/sample-model"
        XCTAssertEqual(
            SetupProbe.embedderModelDirectory(config: config).lastPathComponent,
            "models--sample-org--sample-model",
        )
    }

    func testEmbedderDirectoryScansCacheWhenModelEmpty() throws {
        let defaultModel = try XCTUnwrap(SetupProbe.defaultEmbedderModel())
        let leaf = defaultModel.split(separator: "/").last.map(String.init) ?? defaultModel
        let cache = FileManager.default.temporaryDirectory
            .appendingPathComponent("fastembed-\(UUID().uuidString)", isDirectory: true)
        let expected = "models--sample-org--\(leaf)-onnx"
        let directory = cache.appendingPathComponent(expected)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("onnx".utf8).write(to: directory.appendingPathComponent("model.onnx"))
        defer { try? FileManager.default.trashItem(at: cache, resultingItemURL: nil) }

        var config = AppConfig()
        config.mcp = MCPConfig()
        config.mcp?.fastembedCacheDir = cache.path
        config.mcp?.embedderModel = ""
        XCTAssertEqual(
            SetupProbe.embedderModelDirectory(config: config).lastPathComponent,
            expected,
        )
    }
}
