import Darwin
import Foundation

enum WorkspaceStoreError: LocalizedError {
    case corrupt(quarantined: URL)
    case lockFailed(String)
    case workspaceNotFound(String)

    var errorDescription: String? {
        switch self {
        case .corrupt(let quarantined):
            "workspaces.json could not be decoded; moved to \(quarantined.lastPathComponent)"
        case .lockFailed(let message):
            "workspaces.json lock failed: \(message)"
        case .workspaceNotFound(let id):
            "workspace not found: \(id)"
        }
    }
}

/// Owns `workspaces.json`. Corrupt input is quarantined instead of overwritten.
///
/// The app and the CLI are two writers: the app owns everything except `protocol`,
/// while the CLI edits only `protocol`. Every write is serialized by an advisory
/// lock and re-reads the disk copy first so neither side clobbers the other's fields.
final class WorkspaceStore {
    private let fileURL: URL
    private let lockURL: URL
    private let fileManager = FileManager.default

    init(
        fileURL: URL = AppPaths.configDir.appendingPathComponent("workspaces.json"),
        lockURL: URL? = nil,
    ) {
        self.fileURL = fileURL
        self.lockURL =
            lockURL ?? fileURL.deletingLastPathComponent().appendingPathComponent("workspaces.json.lock")
    }

    func load() throws -> WorkspaceDocument? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            return try WorkspaceJSON.decode(data).normalized()
        } catch {
            let target = quarantineURL()
            try? fileManager.moveItem(at: fileURL, to: target)
            throw WorkspaceStoreError.corrupt(quarantined: target)
        }
    }

    /// App write: preserves protocol edits made by the CLI since the last app load.
    func save(_ document: WorkspaceDocument) throws {
        try withLock {
            let merged = try mergingProtocols(fromDisk: document)
            try write(merged)
        }
    }

    /// CLI write: mutates only `protocol` on the latest disk copy, keeping app fields.
    @discardableResult
    func updateProtocol(
        matching: (Workspace) -> Bool,
        mutate: (inout WorkspaceProtocolConfig) -> Void,
    ) throws -> Workspace {
        try withLock {
            guard var document = try load() else {
                throw WorkspaceStoreError.workspaceNotFound("workspaces.json missing")
            }
            guard let index = document.workspaces.firstIndex(where: matching) else {
                throw WorkspaceStoreError.workspaceNotFound("no matching workspace")
            }
            var config = document.workspaces[index].protocolConfig ?? WorkspaceProtocolConfig()
            mutate(&config)
            document.workspaces[index].protocolConfig = config
            try write(document)
            return document.workspaces[index]
        }
    }

    private func mergingProtocols(fromDisk document: WorkspaceDocument) throws
        -> WorkspaceDocument
    {
        guard fileManager.fileExists(atPath: fileURL.path) else { return document }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw WorkspaceStoreError.lockFailed("read: \(error.localizedDescription)")
        }
        let disk: WorkspaceDocument
        do {
            disk = try WorkspaceJSON.decode(data)
        } catch {
            let target = quarantineURL()
            try? fileManager.moveItem(at: fileURL, to: target)
            throw WorkspaceStoreError.corrupt(quarantined: target)
        }
        let protocols = Dictionary(
            disk.workspaces.map { ($0.id, $0.protocolConfig) },
            uniquingKeysWith: { _, latest in latest },
        )
        var merged = document
        for index in merged.workspaces.indices {
            if let protocolConfig = protocols[merged.workspaces[index].id] {
                merged.workspaces[index].protocolConfig = protocolConfig
            }
        }
        return merged
    }

    private func write(_ document: WorkspaceDocument) throws {
        let data = try WorkspaceJSON.encode(document.normalized())
        try data.write(to: fileURL, options: .atomic)
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        let dir = lockURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            throw WorkspaceStoreError.lockFailed("open: \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else {
            throw WorkspaceStoreError.lockFailed("flock: \(String(cString: strerror(errno)))")
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    private func quarantineURL() -> URL {
        let directory = fileURL.deletingLastPathComponent()
        let base = fileURL.lastPathComponent
        let stamp = Int(Date().timeIntervalSince1970)
        var candidate = directory.appendingPathComponent("\(base).corrupt-\(stamp)")
        var suffix = 1
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base).corrupt-\(stamp)-\(suffix)")
            suffix += 1
        }
        return candidate
    }
}
