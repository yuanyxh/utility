import XCTest

@testable import utility

private final class StubRestoreProtocol: URLProtocol {
    static var cursors: [String] = []
    static var itemCounts: [Int] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body: Data? = {
            if let direct = request.httpBody { return direct }
            guard let stream = request.httpBodyStream else { return nil }
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return data
        }()
        if let body, let object = try? ConfigValue.loadJSON(body) {
            Self.cursors.append(object["cursor"]?.stringValue ?? "")
            Self.itemCounts.append(object["items"]?.arrayValue?.count ?? 0)
        }
        let payload = Data(#"{"ok":true,"processed":200,"total":250,"next_cursor":"","truncated":false}"#.utf8)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class StorageAdminRestoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        StubRestoreProtocol.cursors = []
        StubRestoreProtocol.itemCounts = []
        StorageAdminClient.makeSessionConfiguration = {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [StubRestoreProtocol.self]
            return config
        }
    }

    override func tearDown() {
        StorageAdminClient.makeSessionConfiguration = {
            URLSessionConfiguration.ephemeral
        }
        super.tearDown()
    }

    func testRestoreSendsFullItemsWithBatchCursor() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("storage-admin-restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let runtimeDir = root.appendingPathComponent(GatewayRuntimeContract.runtimeDir)
        try FileManager.default.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
        try Data(#"{"port":9001}"#.utf8).write(
            to: runtimeDir.appendingPathComponent("\(GatewayRuntimeContract.gatewayEdgeService).json")
        )
        let storageDir = root.appendingPathComponent("storage")
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        let count = 250
        let manifest = ConfigValue.object([
            "schema": .string(StorageAdminContract.backupSchema),
            "snapshot_version": .int(StorageAdminContract.backupVersion),
            "driver": .string(StorageAdminContract.enterpriseDriver),
            "records": .int(count),
        ])
        try manifest.jsonData(pretty: false).write(
            to: storageDir.appendingPathComponent("manifest.json")
        )
        let lines = (0..<count).map { index in
            "{\"id\":\"rec-\(index)\",\"content\":\"synthetic \(index)\"}"
        }
        try (lines.joined(separator: "\n") + "\n").write(
            to: storageDir.appendingPathComponent("records.jsonl"),
            atomically: true,
            encoding: .utf8
        )

        try StorageAdminClient.restoreSnapshot(
            from: root,
            config: AppConfig(),
            configDir: root,
            log: { _ in }
        )

        XCTAssertEqual(StubRestoreProtocol.cursors, ["0", "200"])
        XCTAssertEqual(StubRestoreProtocol.itemCounts, [count, count])
    }
}
