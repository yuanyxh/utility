import CryptoKit
import XCTest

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

    func testIntegralDoubleNumbersInManifestAreAccepted() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        var root = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        root["schema_version"] = .double(1)
        root["contract_version"] = .double(1)
        root["point_count"] = .double(Double(root["point_count"]?.intValue ?? 0))
        root["shard_count"] = .double(Double(root["shard_count"]?.intValue ?? 0))
        var embedder = root["embedder"] ?? .object([:])
        embedder["dims"] = .double(Double(embedder["dims"]?.intValue ?? 0))
        root["embedder"] = embedder
        try root.jsonData(pretty: true, sortedKeys: true).write(to: manifestURL, options: .atomic)
        XCTAssertNoThrow(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: ""))
    }

    func testIncompleteEmbedderAndPointMismatchesAreRejected() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        let original = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))

        var incomplete = original
        incomplete["status"] = .string("incomplete")
        try writeJSON(incomplete, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotIncomplete = $0 else { return XCTFail("unexpected \($0)") }
        }

        var mismatch = original
        var embedder = mismatch["embedder"] ?? .object([:])
        embedder["model"] = .string("other/model")
        mismatch["embedder"] = embedder
        try writeJSON(mismatch, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotEmbedderMismatch = $0 else { return XCTFail("unexpected \($0)") }
        }

        var points = original
        points["point_count"] = .int(2)
        try writeJSON(points, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotPointMismatch = $0 else { return XCTFail("unexpected \($0)") }
        }
    }

    func testEmptyCollectionSnapshotIsAccepted() throws {
        let snapshot = root.appendingPathComponent("empty-snapshot", isDirectory: true)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        let manifest: ConfigValue = .object([
            "package": .string("agent-gateway"),
            "contract_version": .int(1),
            "schema": .string(GatewayMemoryContract.snapshotSchema),
            "schema_version": .int(GatewayMemoryContract.snapshotSchemaVersion),
            "created_at": .string("2026-12-21T00:00:00.000Z"),
            "updated_at": .string("2026-12-21T00:00:00.000Z"),
            "status": .string("complete"),
            "embedder": .object([
                "model": .string(GatewayMemoryContract.defaultEmbedderModel),
                "tag": .string(GatewayMemoryContract.defaultEmbedderTag),
                "dims": .int(GatewayMemoryContract.defaultEmbedderDims),
                "identity": .string(GatewayMemoryContract.defaultEmbedderIdentity),
                "query_prefix": .string(""),
                "doc_prefix": .string(""),
                "max_tokens": .int(GatewayMemoryContract.defaultEmbedderMaxTokens),
            ]),
            "batch_size": .int(256),
            "max_points": .null,
            "time_budget_seconds": .null,
            "collections": .array([]),
            "collection_names": .array([]),
            "point_count": .int(0),
            "payload_count": .int(0),
            "expected_point_count": .int(0),
            "shard_count": .int(0),
            "shards": .array([]),
            "cursor": .object([:]),
        ])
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
        let manifest: ConfigValue = .object([
            "formatVersion": .int(1),
            "appVersion": .string("test"),
            "createdAt": .string("2026-12-21T00:00:00Z"),
            "includesSecrets": .bool(false),
            "scope": .array([.string("memory")]),
            "files": .array([]),
            "external": .array([]),
            "sourcePaths": .object([:]),
        ])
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
        var files: [ConfigValue] = []
        let enumerator = FileManager.default.enumerator(at: staging, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = enumerator?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let rootPath = staging.resolvingSymlinksInPath().path
            let filePath = url.resolvingSymlinksInPath().path
            let relative = String(filePath.dropFirst(rootPath.count + 1))
            if relative == "manifest.json" { continue }
            let data = try Data(contentsOf: url)
            files.append(
                .object([
                    "path": .string(relative),
                    "sha256": .string(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()),
                    "bytes": .int(data.count),
                ]))
        }
        let manifest: ConfigValue = .object([
            "formatVersion": .int(1),
            "appVersion": .string("test"),
            "createdAt": .string("2026-12-21T00:00:00Z"),
            "includesSecrets": .bool(false),
            "scope": .array([.string("memory")]),
            "files": .array(files),
            "external": .array([]),
            "sourcePaths": .object([:]),
        ])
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
        let hostText = try String(contentsOf: configFile, encoding: .utf8)
        let host = try ConfigValue.loadYAML(hostText)
        XCTAssertEqual(host["mcp"]?["qdrantPath"]?.stringValue, destination.path)
        let gatewayData = try Data(contentsOf: gatewayFile)
        let gateway = try ConfigValue.loadJSON(gatewayData)
        XCTAssertEqual(gateway["memory"]?["qdrantPath"]?.stringValue, destination.path)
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

    func testManifestStructureRejectsMissingContractFields() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        let original = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))

        func assertInvalid(_ mutate: (inout ConfigValue) -> Void) throws {
            var root = original
            mutate(&root)
            try writeJSON(root, to: manifestURL)
            XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
                guard case ArchiveError.snapshotInvalid = $0 else {
                    return XCTFail("unexpected \($0)")
                }
            }
        }

        try assertInvalid { root in
            root["cursor"] = .string("not-object")
        }
        try assertInvalid { root in
            root["collection_names"] = .array([.string("cold:other")])
        }
        try assertInvalid { root in
            var collections = root["collections"]?.arrayValue ?? []
            var collection = collections[0]
            collection["status"] = .null
            collections[0] = collection
            root["collections"] = .array(collections)
        }
        try assertInvalid { root in
            var collections = root["collections"]?.arrayValue ?? []
            var collection = collections[0]
            var shards = collection["shards"]?.arrayValue ?? []
            var shard = shards[0]
            shard["sha256"] = .null
            shards[0] = shard
            collection["shards"] = .array(shards)
            collections[0] = collection
            root["collections"] = .array(collections)
        }
        try assertInvalid { root in
            var collections = root["collections"]?.arrayValue ?? []
            var collection = collections[0]
            collection["store"] = .string("warm")
            collections[0] = collection
            root["collections"] = .array(collections)
        }
        try assertInvalid { root in
            var collections = root["collections"]?.arrayValue ?? []
            var collection = collections[0]
            collection["vector_config"] = .object(["kind": .string("hybrid")])
            collections[0] = collection
            root["collections"] = .array(collections)
        }
        try assertInvalid { root in
            var shards = root["shards"]?.arrayValue ?? []
            var shard = shards[0]
            shard["store"] = nil
            shards[0] = shard
            root["shards"] = .array(shards)
        }
    }

    func testManifestTotalsMismatchAreRejected() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        let original = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        var root = original
        root["expected_point_count"] = .int(2)
        try writeJSON(root, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotPointMismatch = $0 else {
                return XCTFail("unexpected \($0)")
            }
        }
    }

    func testCollectionStatusMustBeComplete() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        var root = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        var collections = root["collections"]?.arrayValue ?? []
        var collection = collections[0]
        collection["status"] = .string("incomplete")
        collections[0] = collection
        root["collections"] = .array(collections)
        try writeJSON(root, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotIncomplete = $0 else {
                return XCTFail("unexpected \($0)")
            }
        }
    }

    func testFlatShardListMustMatchCollections() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        var root = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        var shards = root["shards"]?.arrayValue ?? []
        var shard = shards[0]
        shard["point_count"] = .int(2)
        shards[0] = shard
        root["shards"] = .array(shards)
        try writeJSON(root, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotPointMismatch = $0 else {
                return XCTFail("unexpected \($0)")
            }
        }
    }

    func testMaxPointsQuotaIsRejected() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        var root = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        root["max_points"] = .int(0)
        try writeJSON(root, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotFailed(let code, _) = $0 else {
                return XCTFail("unexpected \($0)")
            }
            XCTAssertEqual(code, ProtocolConventions.ErrorCode.Memory.snapshotQuotaExceeded)
        }
    }

    func testDuplicateShardFileIsRejected() throws {
        let snapshot = try makeSnapshot()
        let manifestURL = snapshot.appendingPathComponent("manifest.json")
        var root = try ConfigValue.loadJSON(Data(contentsOf: manifestURL))
        var collections = root["collections"]?.arrayValue ?? []
        var duplicate = collections[0]
        duplicate["name"] = .string("mirror")
        collections.append(duplicate)
        root["collections"] = .array(collections)
        root["collection_names"] = .array([.string("cold:knowledge_base"), .string("cold:mirror")])
        root["point_count"] = .int(2)
        root["payload_count"] = .int(2)
        root["expected_point_count"] = .int(2)
        root["shard_count"] = .int(2)
        var shards = root["shards"]?.arrayValue ?? []
        var mirrorShard = shards[0]
        mirrorShard["collection"] = .string("mirror")
        shards.append(mirrorShard)
        root["shards"] = .array(shards)
        try writeJSON(root, to: manifestURL)
        XCTAssertThrowsError(try MemorySnapshotValidator.validate(directory: snapshot, configuredModel: "")) {
            guard case ArchiveError.snapshotInvalid = $0 else {
                return XCTFail("unexpected \($0)")
            }
        }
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
        let manifest: ConfigValue = .object([
            "package": .string("agent-gateway"),
            "contract_version": .int(1),
            "schema": .string(GatewayMemoryContract.snapshotSchema),
            "schema_version": .int(GatewayMemoryContract.snapshotSchemaVersion),
            "created_at": .string("2026-12-21T00:00:00.000Z"),
            "updated_at": .string("2026-12-21T00:00:00.000Z"),
            "status": .string("complete"),
            "embedder": .object([
                "model": .string(GatewayMemoryContract.defaultEmbedderModel),
                "tag": .string(GatewayMemoryContract.defaultEmbedderTag),
                "dims": .int(GatewayMemoryContract.defaultEmbedderDims),
                "identity": .string(GatewayMemoryContract.defaultEmbedderIdentity),
                "query_prefix": .string(""),
                "doc_prefix": .string(""),
                "max_tokens": .int(GatewayMemoryContract.defaultEmbedderMaxTokens),
            ]),
            "batch_size": .int(256),
            "max_points": .null,
            "time_budget_seconds": .null,
            "collections": .array([
                .object([
                    "store": .string("cold"),
                    "name": .string("knowledge_base"),
                    "point_count": .int(1),
                    "payload_count": .int(1),
                    "expected_point_count": .int(1),
                    "vector_config": .object([
                        "kind": .string("dense"),
                        "size": .int(GatewayMemoryContract.defaultEmbedderDims),
                        "distance": .string("Cosine"),
                    ]),
                    "sparse_vectors": .array([]),
                    "status": .string("complete"),
                    "cursor": .null,
                    "shards": .array([
                        .object([
                            "file": .string("shards/cold_knowledge_base_000000.jsonl"),
                            "point_count": .int(1),
                            "payload_count": .int(1),
                            "sha256": .string(digest),
                        ])
                    ]),
                ])
            ]),
            "collection_names": .array([.string("cold:knowledge_base")]),
            "point_count": .int(1),
            "payload_count": .int(1),
            "expected_point_count": .int(1),
            "shard_count": .int(1),
            "shards": .array([
                .object([
                    "store": .string("cold"),
                    "collection": .string("knowledge_base"),
                    "file": .string("shards/cold_knowledge_base_000000.jsonl"),
                    "point_count": .int(1),
                    "payload_count": .int(1),
                    "sha256": .string(digest),
                ])
            ]),
            "cursor": .object(["cold:knowledge_base": .null]),
        ])
        try writeJSON(manifest, to: snapshot.appendingPathComponent("manifest.json"))
    }

    private func writeJSON(_ object: ConfigValue, to url: URL) throws {
        let data = try object.jsonData(pretty: false, sortedKeys: true)
        try data.write(to: url, options: .atomic)
    }
}
