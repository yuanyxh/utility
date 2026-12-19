import XCTest
@testable import utility

final class RerankEnvironmentTests: XCTestCase {
    func testRerankEnvironmentInjectsModelDirectory() {
        let env = PythonScriptRunner.rerankEnvironment()
        XCTAssertEqual(env["RERANK_MODEL_DIR"], AppPaths.rerankerModelDir.path)
        XCTAssertFalse(env["RERANK_MODEL_DIR"]?.isEmpty ?? true)
    }

    func testSelfManagedStillInjectsRerankModelDirectory() {
        let env = PythonScriptRunner.baseEnvironment(selfManaged: true)
        XCTAssertEqual(env["RERANK_MODEL_DIR"], AppPaths.rerankerModelDir.path)
        let overrides = PythonScriptRunner.taskEnvironmentOverrides(
            memoryServerURL: "http://127.0.0.1:9001", excludeTags: "consolidated", selfManaged: true,
        )
        XCTAssertEqual(overrides["RERANK_MODEL_DIR"], AppPaths.rerankerModelDir.path)
    }
}
