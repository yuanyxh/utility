import Darwin
import Foundation

enum WorkspaceProjectRegistryError: LocalizedError {
    case lockFailed(String)
    case corruptRegistry(URL)
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .lockFailed(let message):
            "projects.json lock failed: \(message)"
        case .corruptRegistry(let url):
            "projects.json is not valid: \(url.path)"
        case .readFailed(let message):
            "projects.json read failed: \(message)"
        }
    }
}

/// Mirrors trusted local workspaces into the gateway project whitelist.
struct WorkspaceProjectRegistry {
    private struct Entry: Codable, Equatable {
        var projectID: String
        var root: String
        var scopeID: String
        var tenantID: String

        enum CodingKeys: String, CodingKey {
            case projectID = "project_id"
            case root
            case scopeID = "scope_id"
            case tenantID = "tenant_id"
        }
    }

    private struct Document: Encodable {
        let tenantID: String
        let projects: [Entry]

        enum CodingKeys: String, CodingKey {
            case tenantID = "tenant_id"
            case projects
        }
    }

    private let fileURL: URL
    private let lockURL: URL
    private let tenantID: String
    private let scopeID: String
    private let fileManager: FileManager

    init(
        fileURL: URL = AppPaths.configDir.appendingPathComponent("projects.json"),
        lockURL: URL? = nil,
        tenantID: String = GatewayRuntimeContract.defaultTenantID,
        userID: String = NSUserName(),
        fileManager: FileManager = .default,
    ) {
        self.fileURL = fileURL
        self.lockURL =
            lockURL ?? fileURL.deletingLastPathComponent().appendingPathComponent("projects.lock")
        self.tenantID = tenantID
        self.scopeID = UnixSocketIPC.Tenant.personalScopeID(
            tenantID: tenantID, userID: userID)
        self.fileManager = fileManager
    }

    func sync(workspaces: [Workspace]) throws {
        try withLock {
            var entries = try loadUnlocked()
            var changed = false
            for workspace in workspaces {
                guard let root = Self.existingDirectoryRoot(workspace.path) else { continue }
                let entry = Entry(
                    projectID: workspace.id, root: root, scopeID: scopeID, tenantID: tenantID)
                if let index = entries.firstIndex(where: {
                    $0.tenantID == tenantID && $0.projectID == workspace.id
                }) {
                    if entries[index] != entry {
                        entries[index] = entry
                        changed = true
                    }
                    continue
                }
                if entries.contains(where: { $0.tenantID == tenantID && $0.root == root }) {
                    continue
                }
                entries.append(entry)
                changed = true
            }
            guard changed else { return }
            try writeUnlocked(entries)
        }
    }

    func unregister(workspaceID: String) throws {
        try withLock {
            guard fileManager.fileExists(atPath: fileURL.path) else { return }
            var entries = try loadUnlocked()
            let before = entries.count
            entries.removeAll { $0.tenantID == tenantID && $0.projectID == workspaceID }
            guard entries.count != before else { return }
            try writeUnlocked(entries)
        }
    }

    private func loadUnlocked() throws -> [Entry] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw WorkspaceProjectRegistryError.readFailed(error.localizedDescription)
        }
        guard !data.starts(with: [0xEF, 0xBB, 0xBF]) else {
            throw WorkspaceProjectRegistryError.corruptRegistry(fileURL)
        }
        let root: ConfigValue
        do {
            root = try ConfigValue.loadJSON(data)
        } catch {
            throw WorkspaceProjectRegistryError.corruptRegistry(fileURL)
        }
        let rawItems = try rawItems(from: root)
        return rawItems.compactMap { parseEntry($0) }
    }

    private func rawItems(from root: ConfigValue) throws -> [ConfigValue] {
        switch root {
        case .array(let items):
            return items
        case .object(let object):
            if let projects = object["projects"], projects != .null {
                guard case .array(let items) = projects else {
                    throw WorkspaceProjectRegistryError.corruptRegistry(fileURL)
                }
                return items
            }
            return object.compactMap { key, value -> ConfigValue? in
                guard case .object(var entry) = value else { return nil }
                entry["project_id"] = .string(key)
                return .object(entry)
            }
        default:
            throw WorkspaceProjectRegistryError.corruptRegistry(fileURL)
        }
    }

    private func parseEntry(_ raw: ConfigValue) -> Entry? {
        guard case .object(let item) = raw else { return nil }
        guard
            let projectID = Self.pythonString(
                Self.pythonOr(item["project_id"], item["id"])
            )?.trimmingCharacters(in: .whitespacesAndNewlines),
            !projectID.isEmpty
        else { return nil }
        guard let rawRoot = Self.rootString(Self.pythonOr(item["root"], item["path"])),
            let root = Self.normalizedRoot(rawRoot)
        else { return nil }
        guard
            let rawTenant = Self.pythonOr(item["tenant_id"], .string(tenantID)),
            let tenant = Self.pythonString(rawTenant)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            tenant == tenantID
        else { return nil }
        guard
            let rawScope = Self.pythonOr(item["scope_id"], .string(scopeID)),
            let scope = Self.pythonString(rawScope)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            Self.isValidScopeID(scope)
        else { return nil }
        return Entry(projectID: projectID, root: root, scopeID: scope, tenantID: tenant)
    }

    private func writeUnlocked(_ entries: [Entry]) throws {
        try fileManager.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(Document(tenantID: tenantID, projects: entries))
        data.append(0x0A)
        try data.write(to: fileURL, options: .atomic)
        try? fileManager.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try fileManager.createDirectory(
            at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            throw WorkspaceProjectRegistryError.lockFailed(
                "open: \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else {
            throw WorkspaceProjectRegistryError.lockFailed(
                "flock: \(String(cString: strerror(errno)))")
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    private static func pythonOr(_ value: ConfigValue?, _ fallback: ConfigValue?) -> ConfigValue? {
        guard let value, isTruthy(value) else { return fallback }
        return value
    }

    private static func isTruthy(_ value: ConfigValue) -> Bool {
        switch value {
        case .null: false
        case .bool(let flag): flag
        case .int(let number): number != 0
        case .double(let number): number != 0
        case .string(let text): !text.isEmpty
        case .array(let items): !items.isEmpty
        case .object(let map): !map.isEmpty
        }
    }

    private static func pythonString(_ value: ConfigValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text): return text
        case .int(let number): return String(number)
        case .double(let number): return String(number)
        case .bool(let flag): return flag ? "True" : "False"
        case .null, .array, .object: return nil
        }
    }

    private static func rootString(_ value: ConfigValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        return text
    }

    private static func isValidScopeID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard (1...192).contains(bytes.count), let first = bytes.first else { return false }
        func isAlphaNumeric(_ byte: UInt8) -> Bool {
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
        guard isAlphaNumeric(first) else { return false }
        return bytes.allSatisfy {
            isAlphaNumeric($0) || $0 == 46 || $0 == 95 || $0 == 58 || $0 == 45
        }
    }

    private static func normalizedRoot(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        var components: [String] = []
        for part in expanded.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if !components.isEmpty { components.removeLast() }
            } else {
                components.append(String(part))
            }
        }
        return "/" + components.joined(separator: "/")
    }

    private static func existingDirectoryRoot(_ raw: String) -> String? {
        guard let normalized = normalizedRoot(raw) else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectory),
            isDirectory.boolValue
        else { return nil }
        guard let resolved = normalized.withCString({ realpath($0, nil) }) else {
            return normalized
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
