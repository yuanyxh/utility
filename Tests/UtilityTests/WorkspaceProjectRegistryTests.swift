import Darwin
import XCTest

@testable import utility

final class WorkspaceProjectRegistryTests: XCTestCase {
    private struct StoredDocument: Decodable {
        let tenantID: String?
        let projects: [StoredEntry]

        enum CodingKeys: String, CodingKey {
            case tenantID = "tenant_id"
            case projects
        }
    }

    private struct StoredEntry: Codable, Equatable {
        let projectID: String
        let root: String
        let scopeID: String
        let tenantID: String

        enum CodingKeys: String, CodingKey {
            case projectID = "project_id"
            case root
            case scopeID = "scope_id"
            case tenantID = "tenant_id"
        }
    }

    private func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("project-registry-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeProject(in dir: URL, name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func canonical(_ url: URL) -> String {
        guard let resolved = url.path.withCString({ realpath($0, nil) }) else {
            return url.standardizedFileURL.path
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private func registry(in dir: URL, userID: String = "alice") -> WorkspaceProjectRegistry {
        WorkspaceProjectRegistry(
            fileURL: dir.appendingPathComponent("projects.json"),
            userID: userID,
        )
    }

    private func readEntries(in dir: URL) throws -> StoredDocument {
        let data = try Data(contentsOf: dir.appendingPathComponent("projects.json"))
        return try JSONDecoder().decode(StoredDocument.self, from: data)
    }

    private func writeEntries(_ entries: [StoredEntry], in dir: URL) throws {
        struct Document: Encodable {
            let tenantID: String
            let projects: [StoredEntry]

            enum CodingKeys: String, CodingKey {
                case tenantID = "tenant_id"
                case projects
            }
        }
        let data = try JSONEncoder().encode(Document(tenantID: "local", projects: entries))
        try data.write(to: dir.appendingPathComponent("projects.json"), options: .atomic)
    }

    func testSyncRegistersCanonicalRootAndPersonalScope() throws {
        let dir = makeTempDir()
        let project = try makeProject(in: dir, name: "project")
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: project)
        let workspace = Workspace(id: "ws-alpha", name: "alpha", path: link.path)

        try registry(in: dir).sync(workspaces: [workspace])

        let document = try readEntries(in: dir)
        XCTAssertEqual(document.tenantID, "local")
        XCTAssertEqual(
            document.projects,
            [
                StoredEntry(
                    projectID: "ws-alpha",
                    root: canonical(project),
                    scopeID: "personal:alice",
                    tenantID: "local",
                )
            ],
        )
        try registry(in: dir).sync(workspaces: [workspace])
        XCTAssertEqual(try readEntries(in: dir).projects.count, 1)
    }

    func testSyncPreservesManualEntriesAndDeduplicatesByRoot() throws {
        let dir = makeTempDir()
        let first = try makeProject(in: dir, name: "first")
        let second = try makeProject(in: dir, name: "second")
        let manual = StoredEntry(
            projectID: "manual",
            root: canonical(first),
            scopeID: "personal:alice",
            tenantID: "local",
        )
        try writeEntries([manual], in: dir)

        try registry(in: dir).sync(workspaces: [
            Workspace(id: "ws-first", name: "first", path: first.path),
            Workspace(id: "ws-second", name: "second", path: second.path),
        ])

        XCTAssertEqual(
            Set(try readEntries(in: dir).projects.map(\.projectID)),
            ["manual", "ws-second"],
        )
        try registry(in: dir).unregister(workspaceID: "ws-second")
        XCTAssertEqual(try readEntries(in: dir).projects, [manual])
    }

    func testSyncUpdatesManagedEntryAndSkipsMissingPath() throws {
        let dir = makeTempDir()
        let project = try makeProject(in: dir, name: "project")
        try writeEntries(
            [
                StoredEntry(
                    projectID: "ws-managed",
                    root: "/stale/root",
                    scopeID: "personal:other",
                    tenantID: "local",
                )
            ],
            in: dir,
        )

        try registry(in: dir).sync(workspaces: [
            Workspace(id: "ws-managed", name: "managed", path: project.path),
            Workspace(id: "ws-missing", name: "missing", path: dir.appendingPathComponent("missing").path),
        ])

        XCTAssertEqual(
            try readEntries(in: dir).projects,
            [
                StoredEntry(
                    projectID: "ws-managed",
                    root: canonical(project),
                    scopeID: "personal:alice",
                    tenantID: "local",
                )
            ],
        )
    }

    func testGatewayFormatsAreParsedAndIneffectiveEntriesDoNotBlockRegistration() throws {
        let dir = makeTempDir()
        let project = try makeProject(in: dir, name: "project")
        let other = try makeProject(in: dir, name: "other")
        let root = canonical(project)
        let otherRoot = canonical(other)
        let nonCanonicalRoot = project.path
        XCTAssertNotEqual(root, nonCanonicalRoot)
        let fileURL = dir.appendingPathComponent("projects.json")

        try Data("[]".utf8).write(to: fileURL)
        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-array", name: "a", path: project.path)])
        XCTAssertEqual(
            try readEntries(in: dir).projects.map(\.projectID),
            ["ws-array"],
        )

        try Data("{}".utf8).write(to: fileURL)
        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-empty", name: "e", path: project.path)])
        XCTAssertEqual(try readEntries(in: dir).projects.map(\.projectID), ["ws-empty"])

        let mapPayload: ConfigValue = .object([
            "manual": .object([
                "root": .string(otherRoot),
                "scope_id": .string("personal:alice"),
                "tenant_id": .string("local"),
            ]),
            "legacy": .object([
                "id": .string("ignored"),
                "path": .string(otherRoot),
                "scope_id": .string("bad scope!"),
                "tenant_id": .string("local"),
            ]),
        ])
        try mapPayload.jsonData(pretty: true, sortedKeys: true).write(to: fileURL)
        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-map", name: "m", path: project.path)])
        XCTAssertEqual(
            Set(try readEntries(in: dir).projects.map(\.projectID)),
            ["manual", "ws-map"],
        )

        let arrayPayload: ConfigValue = .array([
            .object(["id": .string("legacy-item"), "path": .string(otherRoot)]),
            .object(["project_id": .string(""), "root": .string(otherRoot)]),
        ])
        try arrayPayload.jsonData(pretty: true, sortedKeys: true).write(to: fileURL)
        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-array2", name: "a2", path: project.path)])
        XCTAssertEqual(
            Set(try readEntries(in: dir).projects.map(\.projectID)),
            ["legacy-item", "ws-array2"],
        )

        let ineffective = StoredEntry(
            projectID: "manual-link",
            root: nonCanonicalRoot,
            scopeID: "personal:alice",
            tenantID: "local",
        )
        try writeEntries([ineffective], in: dir)
        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-strict", name: "s", path: project.path)])
        let entries = try readEntries(in: dir).projects
        XCTAssertEqual(entries.map(\.projectID), ["manual-link", "ws-strict"])
        XCTAssertEqual(entries.last?.root, root)
    }

    func testArrayItemWithNonStringPathIsSkippedAndRegistryStillUsable() throws {
        let dir = makeTempDir()
        let project = try makeProject(in: dir, name: "project")
        let fileURL = dir.appendingPathComponent("projects.json")
        let payload: ConfigValue = .array([
            .object(["project_id": .string("invalid"), "root": .int(42)])
        ])
        try payload.jsonData(pretty: true, sortedKeys: true).write(to: fileURL)

        try registry(in: dir).sync(
            workspaces: [Workspace(id: "ws-ok", name: "ok", path: project.path)])
        XCTAssertEqual(try readEntries(in: dir).projects.map(\.projectID), ["ws-ok"])
    }

    func testCorruptRegistryIsRejectedWithoutOverwrite() throws {
        let dir = makeTempDir()
        let project = try makeProject(in: dir, name: "project")
        let fileURL = dir.appendingPathComponent("projects.json")
        let original = Data("{not json".utf8)
        try original.write(to: fileURL)

        XCTAssertThrowsError(
            try registry(in: dir).sync(
                workspaces: [Workspace(id: "ws-a", name: "a", path: project.path)])
        ) { error in
            guard case WorkspaceProjectRegistryError.corruptRegistry = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: fileURL), original)

        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("[]".utf8)
        try bom.write(to: fileURL)
        XCTAssertThrowsError(
            try registry(in: dir).sync(
                workspaces: [Workspace(id: "ws-a", name: "a", path: project.path)])
        ) { error in
            guard case WorkspaceProjectRegistryError.corruptRegistry = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: fileURL), bom)
    }

    func testConcurrentSyncsKeepAllEntries() throws {
        let dir = makeTempDir()
        let workspaces = try (0..<8).map { index in
            Workspace(
                id: "ws-\(index)", name: "w\(index)",
                path: try makeProject(in: dir, name: "project-\(index)").path,
            )
        }
        let failureLock = NSLock()
        var failures: [Error] = []
        DispatchQueue.concurrentPerform(iterations: workspaces.count) { index in
            do {
                try registry(in: dir).sync(workspaces: [workspaces[index]])
            } catch {
                failureLock.lock()
                failures.append(error)
                failureLock.unlock()
            }
        }
        XCTAssertEqual(failures.map(\.localizedDescription), [])
        XCTAssertEqual(
            Set(try readEntries(in: dir).projects.map(\.projectID)),
            Set(workspaces.map(\.id)),
        )
    }
}
