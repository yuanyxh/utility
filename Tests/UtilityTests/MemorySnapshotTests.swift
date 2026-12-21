import CryptoKit
import XCTest
import Yams

@testable import utility

final class MemorySnapshotTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("memory-snapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.trashItem(at: root, resultingItemURL: nil)
    }

    func testValidSnapshotPassesHostValidation() throws {
        let snapshot = try makeSnapshot()
        let manifest = try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")
        XCTAssertEqual(manifest.embedder.model, GatewayMemoryContract.defaultEmbedderModel)
        XCTAssertEqual(manifest.embedder.dims, GatewayMemoryContract.defaultEmbedderDims)
        XCTAssertEqual(manifest.pointCount, 1)
        XCTAssertEqual(manifest.shardCount, 1)
    }

    func testMissingDirectoryAndManifestAreRejected() throws {
        let missing = root.appendingPathComponent("missing")
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: missing, configuredModel: "")) {
            guard case ArchiveError.snapshotMissing = $0 else { return XCTFail("unexpected \($0)") }
        }
        let empty = root.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: empty, configuredModel: "")) {
            guard case ArchiveError.snapshotMissing = $0 else { return XCTFail("unexpected \($0)") }
        }
    }

    func testIncompleteEmbedderAndPointMismatchesAreRejected() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        let original = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]

        var incomplete = original
        incomplete["status"] = "incomplete"
        try writeJSON(incomplete, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotIncomplete = $0 else { return XCTFail("unexpected \($0)") }
        }

        var mismatch = original
        var embedder = mismatch["embedder"] as! [String: Any]
        embedder["model"] = "other/model"
        mismatch["embedder"] = embedder
        try writeJSON(mismatch, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotEmbedderMismatch = $0 else { return XCTFail("unexpected \($0)") }
        }

        var points = original
        points["point_count"] = 2
        try writeJSON(points, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotPointMismatch = $0 else { return XCTFail("unexpected \($0)") }
        }
    }

    func testEmptyCollectionSnapshotIsAccepted() throws {
        let snapshot = root.appendingPathComponent("empty-snapshot", isDirectory: true)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "package": "agent-gateway",
            "contract_version": 1,
            "schema": GatewayMemoryContract.snapshotSchema,
            "schema_version": GatewayMemoryContract.snapshotSchemaVersion,
            "created_at": "2026-12-21T00:00:00.000Z",
            "updated_at": "2026-12-21T00:00:00.000Z",
            "status": "complete",
            "embedder": [
                "model": GatewayMemoryContract.defaultEmbedderModel,
                "tag": GatewayMemoryContract.defaultEmbedderTag,
                "dims": GatewayMemoryContract.defaultEmbedderDims,
                "identity": GatewayMemoryContract.defaultEmbedderIdentity,
                "query_prefix": "",
                "doc_prefix": "",
                "max_tokens": GatewayMemoryContract.defaultEmbedderMaxTokens,
            ],
            "batch_size": 256,
            "max_points": NSNull(),
            "time_budget_seconds": NSNull(),
            "collections": [],
            "collection_names": [],
            "point_count": 0,
            "payload_count": 0,
            "expected_point_count": 0,
            "shard_count": 0,
            "shards": [],
            "cursor": [:],
        ]
        try writeJSON(manifest, to: snapshot.appendingPathComponent("manifest.json"))
        let parsed = try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")
        XCTAssertEqual(parsed.pointCount, 0)
        XCTAssertTrue(parsed.collections.isEmpty)
    }

    func testConfiguredModelMismatchAndMissingShardAreRejected() throws {
        let snapshot = try makeSnapshot()
        XCTAssertThrowsError(
            try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "other/model")
        ) {
            guard case ArchiveError.snapshotEmbedderMismatch = $0 else { return XCTFail("unexpected \($0)") }
        }
        try FileManager.default.trashItem(
            at: snapshot.appendingPathComponent("shards/cold_knowledge_base_000000.jsonl"),
            resultingItemURL: nil,
        )
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotMissing = $0 else { return XCTFail("unexpected \($0)") }
        }
    }

    func testArchiveScopeIncludesMemorySnapshotOnlyWhenQdrantExists() throws {
        let configDir = root.appendingPathComponent("config", isDirectory: true)
        let qdrant = configDir.appendingPathComponent("data/qdrant", isDirectory: true)
        try FileManager.default.createDirectory(at: qdrant, withIntermediateDirectories: true)
        let config = AppConfig()
        let members = ArchiveScope.memory.members(config: config, configDir: configDir)
        let snapshot = members.first { $0.kind == .memorySnapshot }
        XCTAssertEqual(snapshot?.archivePath, "data/snapshots/memory")
        XCTAssertEqual(snapshot?.sourceURL.standardizedFileURL, qdrant.standardizedFileURL)
        let emptyDir = root.appendingPathComponent("empty-config", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        let empty = ArchiveScope.memory.members(config: config, configDir: emptyDir)
        XCTAssertFalse(empty.contains { $0.kind == .memorySnapshot })
    }

    func testArchiveValidationRequiresSnapshotForMemoryScope() throws {
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "formatVersion": 1,
            "appVersion": "test",
            "createdAt": "2026-12-21T00:00:00Z",
            "includesSecrets": false,
            "scope": ["memory"],
            "files": [],
            "external": [],
            "sourcePaths": [:],
        ]
        try writeJSON(manifest, to: staging.appendingPathComponent("manifest.json"))
        let archive = root.appendingPathComponent("archive.zip")
        let zip = ProcessRunner.runSync(
            ["/usr/bin/ditto", "-c", "-k", "--norsrc", staging.path, archive.path], timeout: 60
        )
        XCTAssertTrue(zip.ok)
        XCTAssertThrowsError(try ConfigArchive.validate(archive: archive, configDir: root)) {
            guard case ArchiveError.snapshotMissing = $0 else { return XCTFail("unexpected \($0)") }
        }
    }

    func testArchiveValidationAcceptsCompleteSnapshot() throws {
        let staging = root.appendingPathComponent("valid-staging", isDirectory: true)
        let snapshot = staging.appendingPathComponent("data/snapshots/memory", isDirectory: true)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: staging.appendingPathComponent("config", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "mcp: {}\n".write(
            to: staging.appendingPathComponent("config/config.yaml"),
            atomically: true,
            encoding: .utf8
        )
        try makeSnapshotFiles(at: snapshot)
        var files: [[String: Any]] = []
        let enumerator = FileManager.default.enumerator(at: staging, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = enumerator?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let rootPath = staging.resolvingSymlinksInPath().path
            let filePath = url.resolvingSymlinksInPath().path
            let relative = String(filePath.dropFirst(rootPath.count + 1))
            if relative == "manifest.json" { continue }
            let data = try Data(contentsOf: url)
            files.append([
                "path": relative,
                "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                "bytes": data.count,
            ])
        }
        let manifest: [String: Any] = [
            "formatVersion": 1,
            "appVersion": "test",
            "createdAt": "2026-12-21T00:00:00Z",
            "includesSecrets": false,
            "scope": ["memory"],
            "files": files,
            "external": [],
            "sourcePaths": [:],
        ]
        try writeJSON(manifest, to: staging.appendingPathComponent("manifest.json"))
        let archive = root.appendingPathComponent("valid.zip")
        let zip = ProcessRunner.runSync(
            ["/usr/bin/ditto", "-c", "-k", "--norsrc", staging.path, archive.path], timeout: 60
        )
        XCTAssertTrue(zip.ok)
        let plan = try ConfigArchive.validate(archive: archive, configDir: root)
        XCTAssertTrue(plan.files.contains { $0.path.hasPrefix("data/snapshots/memory/") })
        ConfigArchive.discard(plan)
    }

    func testRewriteQdrantPathUpdatesBothConfigs() throws {
        let configFile = root.appendingPathComponent("config.yaml")
        let gatewayFile = GatewayConfigWriter.fileURL(in: root)
        try "mcp:\n  qdrantPath: /old/qdrant\n".write(
            to: configFile, atomically: true, encoding: .utf8
        )
        try "{\"memory\":{\"qdrantPath\":\"/old/qdrant\"}}".write(
            to: gatewayFile, atomically: true, encoding: .utf8
        )
        let destination = root.appendingPathComponent("new/qdrant", isDirectory: true)
        try ConfigArchive.rewriteQdrantPath(
            configFile: configFile, gatewayConfigFile: gatewayFile, destination: destination
        )
        let host = try Yams.load(yaml: String(contentsOf: configFile, encoding: .utf8)) as? [String: Any]
        let mcp = host?["mcp"] as? [String: Any]
        XCTAssertEqual(mcp?["qdrantPath"] as? String, destination.path)
        let gatewayData = try Data(contentsOf: gatewayFile)
        let gateway = try JSONSerialization.jsonObject(with: gatewayData) as? [String: Any]
        let memory = gateway?["memory"] as? [String: Any]
        XCTAssertEqual(memory?["qdrantPath"] as? String, destination.path)
    }

    func testHotPathUsesLegacyNameForDefaultTag() throws {
        let cold = root.appendingPathComponent("qdrant", isDirectory: true)
        XCTAssertEqual(
            MemorySnapshotService.hotPath(coldRoot: cold, tag: GatewayMemoryContract.legacyEmbedderTag)
                .lastPathComponent,
            "mem0"
        )
        XCTAssertEqual(
            MemorySnapshotService.hotPath(coldRoot: cold, tag: "custom").lastPathComponent,
            "mem0_custom"
        )
        XCTAssertEqual(EmbedderSpecs.tag(for: ""), GatewayMemoryContract.defaultEmbedderTag)
    }

    private func makeSnapshot() throws -> URL {
        let snapshot = root.appendingPathComponent("snapshot-\(UUID().uuidString)", isDirectory: true)
        try makeSnapshotFiles(at: snapshot)
        return snapshot
    }

    private func makeSnapshotFiles(at snapshot: URL) throws {
        let shards = snapshot.appendingPathComponent("shards", isDirectory: true)
        try FileManager.default.createDirectory(at: shards, withIntermediateDirectories: true)
        let line =
            "{\"id\":1,\"vector\":["
            + Array(repeating: "0.0", count: GatewayMemoryContract.defaultEmbedderDims).joined(separator: ",")
            + "],\"payload\":{\"data\":\"probe\"}}\n"
        let shard = shards.appendingPathComponent("cold_knowledge_base_000000.jsonl")
        try line.write(to: shard, atomically: true, encoding: .utf8)
        let digest = SHA256.hash(data: Data(line.utf8)).map { String(format: "%02x", $0) }.joined()
        let manifest: [String: Any] = [
            "package": "agent-gateway",
            "contract_version": 1,
            "schema": GatewayMemoryContract.snapshotSchema,
            "schema_version": GatewayMemoryContract.snapshotSchemaVersion,
            "created_at": "2026-12-21T00:00:00.000Z",
            "updated_at": "2026-12-21T00:00:00.000Z",
            "status": "complete",
            "embedder": [
                "model": GatewayMemoryContract.defaultEmbedderModel,
                "tag": GatewayMemoryContract.defaultEmbedderTag,
                "dims": GatewayMemoryContract.defaultEmbedderDims,
                "identity": GatewayMemoryContract.defaultEmbedderIdentity,
                "query_prefix": "",
                "doc_prefix": "",
                "max_tokens": GatewayMemoryContract.defaultEmbedderMaxTokens,
            ],
            "batch_size": 256,
            "max_points": NSNull(),
            "time_budget_seconds": NSNull(),
            "collections": [
                [
                    "store": "cold",
                    "name": "knowledge_base",
                    "point_count": 1,
                    "payload_count": 1,
                    "expected_point_count": 1,
                    "vector_config": [
                        "kind": "dense", "size": GatewayMemoryContract.defaultEmbedderDims, "distance": "Cosine",
                    ],
                    "sparse_vectors": [],
                    "status": "complete",
                    "cursor": NSNull(),
                    "shards": [
                        [
                            "file": "shards/cold_knowledge_base_000000.jsonl",
                            "point_count": 1,
                            "payload_count": 1,
                            "sha256": digest,
                        ]
                    ],
                ]
            ],
            "collection_names": ["cold:knowledge_base"],
            "point_count": 1,
            "payload_count": 1,
            "expected_point_count": 1,
            "shard_count": 1,
            "shards": [
                [
                    "store": "cold",
                    "collection": "knowledge_base",
                    "file": "shards/cold_knowledge_base_000000.jsonl",
                    "point_count": 1,
                    "payload_count": 1,
                    "sha256": digest,
                ]
            ],
            "cursor": ["cold:knowledge_base": NSNull()],
        ]
        try writeJSON(manifest, to: snapshot.appendingPathComponent("manifest.json"))
    }

    private func writeJSON(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try data.write(to: url, options: .atomic)
    }
}
