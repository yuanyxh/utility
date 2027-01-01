import Foundation

enum StorageAdminContract {
    static let health = "/api/storage/health"
    static let capabilities = "/api/storage/capabilities"
    static let migrate = "/api/storage/migrate"
    static let backup = "/api/storage/backup"
    static let restore = "/api/storage/restore"
    static let enterpriseDriver = "enterprise"
    static let localDriver = "local"
    static let backupSchema = "agent-gateway/storage-backup/v1"
    static let backupVersion = 1
    static let defaultBatch = 200
    static let timeout: TimeInterval = 30
}

enum StorageAdminError: LocalizedError {
    case unreachable(Int)
    case rejected(Int, String)
    case invalidResponse(String)

    var errorDescription: String? {
        switch self {
        case .unreachable(let port):
            "Storage administration service is unreachable on port \(port)"
        case .rejected(let status, let detail):
            "Storage administration request failed (HTTP \(status)): \(detail)"
        case .invalidResponse(let detail):
            "Storage administration response is invalid: \(detail)"
        }
    }
}

enum StorageAdminClient {
    static var makeSessionConfiguration: () -> URLSessionConfiguration = {
        URLSessionConfiguration.ephemeral
    }

    static func isEnterprise(config: AppConfig, configDir: URL) throws -> Bool {
        let response = try capabilities(config: config, configDir: configDir)
        guard let driver = response["driver"]?.stringValue else {
            throw StorageAdminError.invalidResponse("capabilities missing driver")
        }
        switch driver {
        case StorageAdminContract.enterpriseDriver:
            return true
        case StorageAdminContract.localDriver:
            return false
        default:
            throw StorageAdminError.invalidResponse("unknown storage driver \(driver)")
        }
    }

    static func capabilities(config: AppConfig, configDir: URL) throws -> ConfigValue {
        try request(
            method: "GET",
            path: StorageAdminContract.capabilities,
            body: nil,
            config: config,
            configDir: configDir
        )
    }

    static func health(config: AppConfig, configDir: URL) throws -> ConfigValue {
        try request(
            method: "GET",
            path: StorageAdminContract.health,
            body: nil,
            config: config,
            configDir: configDir
        )
    }

    static func exportSnapshot(
        to directory: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void
    ) throws {
        let storageDir = directory.appendingPathComponent("storage")
        let stagingDir = directory.appendingPathComponent(
            "storage.staging-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(
            at: stagingDir, withIntermediateDirectories: true
        )
        let recordsURL = stagingDir.appendingPathComponent("records.jsonl")
        try Data().write(to: recordsURL)
        var cursor = ""
        var total = 0
        while true {
            let body: ConfigValue = .object([
                "cursor": .string(cursor),
                "limit": .int(StorageAdminContract.defaultBatch),
            ])
            let response = try request(
                method: "POST",
                path: StorageAdminContract.backup,
                body: body,
                config: config,
                configDir: configDir
            )
            guard let items = response["items"]?.arrayValue,
                response["ok"]?.boolValue == true
            else {
                throw StorageAdminError.invalidResponse("backup page missing items")
            }
            var page = ""
            for item in items {
                let data = try item.jsonData(pretty: false, sortedKeys: true)
                page.append(String(decoding: data, as: UTF8.self))
                page.append("\n")
            }
            let handle = try FileHandle(forWritingTo: recordsURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            guard let data = page.data(using: .utf8) else {
                throw StorageAdminError.invalidResponse("backup page cannot encode")
            }
            try handle.write(contentsOf: data)
            total += items.count
            cursor = response["next_cursor"]?.stringValue ?? ""
            if cursor.isEmpty || !(response["truncated"]?.boolValue ?? false) {
                break
            }
        }
        let manifest: ConfigValue = .object([
            "schema": .string(StorageAdminContract.backupSchema),
            "snapshot_version": .int(StorageAdminContract.backupVersion),
            "driver": .string(StorageAdminContract.enterpriseDriver),
            "records": .int(total),
        ])
        let data = try manifest.jsonData(pretty: true, sortedKeys: true)
        try data.write(to: stagingDir.appendingPathComponent("manifest.json"))
        if FileManager.default.fileExists(atPath: storageDir.path) {
            _ = try FileManager.default.replaceItemAt(
                storageDir, withItemAt: stagingDir
            )
        } else {
            _ = try FileManager.default.moveItem(at: stagingDir, to: storageDir)
        }
        log("exported \(total) enterprise storage records")
    }

    static func hasSnapshot(directory: URL) -> Bool {
        FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("storage/manifest.json").path
        )
    }

    @discardableResult
    static func validateSnapshot(directory: URL) throws -> [ConfigValue] {
        let storageDir = directory.appendingPathComponent("storage")
        let manifestURL = storageDir.appendingPathComponent("manifest.json")
        let recordsURL = storageDir.appendingPathComponent("records.jsonl")
        let manifestData: Data
        do {
            manifestData = try Data(contentsOf: manifestURL)
        } catch {
            throw ArchiveError.snapshotMissing(manifestURL.lastPathComponent)
        }
        let root: ConfigValue
        do {
            root = try ConfigValue.loadJSON(manifestData)
        } catch {
            throw ArchiveError.snapshotInvalid("storage manifest is not valid JSON")
        }
        guard root.objectValue != nil else {
            throw ArchiveError.snapshotInvalid("storage manifest is not a JSON object")
        }
        guard root["schema"]?.stringValue == StorageAdminContract.backupSchema else {
            throw ArchiveError.snapshotInvalid("storage manifest schema mismatch")
        }
        guard root["snapshot_version"]?.flexibleIntValue == StorageAdminContract.backupVersion else {
            throw ArchiveError.snapshotInvalid("storage manifest snapshot_version mismatch")
        }
        if let schemaVersion = root["schema_version"],
            schemaVersion.flexibleIntValue != StorageAdminContract.backupVersion
        {
            throw ArchiveError.snapshotInvalid("storage manifest schema_version mismatch")
        }
        guard root["driver"]?.stringValue == StorageAdminContract.enterpriseDriver else {
            throw ArchiveError.snapshotInvalid("storage manifest driver mismatch")
        }
        guard let expected = root["records"]?.flexibleIntValue, expected >= 0 else {
            throw ArchiveError.snapshotInvalid("storage manifest records invalid")
        }
        let content: String
        do {
            content = try String(contentsOf: recordsURL, encoding: .utf8)
        } catch {
            throw ArchiveError.snapshotMissing(recordsURL.lastPathComponent)
        }
        var items: [ConfigValue] = []
        for line in content.split(separator: "\n") {
            guard let data = line.data(using: .utf8) else {
                throw StorageAdminError.invalidResponse("storage record cannot encode")
            }
            do {
                items.append(try ConfigValue.loadJSON(data))
            } catch {
                throw ArchiveError.snapshotInvalid("storage record cannot parse")
            }
        }
        guard items.count == expected else {
            throw ArchiveError.snapshotInvalid(
                "storage records \(items.count) != manifest \(expected)"
            )
        }
        return items
    }

    static func restoreSnapshot(
        from directory: URL,
        config: AppConfig,
        configDir: URL,
        log: @escaping (String) -> Void
    ) throws {
        let items = try validateSnapshot(directory: directory)
        var offset = 0
        while offset < items.count {
            let end = min(offset + StorageAdminContract.defaultBatch, items.count)
            let body: ConfigValue = .object([
                "cursor": .string("\(offset)"),
                "limit": .int(StorageAdminContract.defaultBatch),
                "items": .array(items),
            ])
            let response = try request(
                method: "POST",
                path: StorageAdminContract.restore,
                body: body,
                config: config,
                configDir: configDir
            )
            guard response["ok"]?.boolValue == true else {
                throw StorageAdminError.invalidResponse("restore rejected")
            }
            offset = end
            log("restored \(offset)/\(items.count) enterprise storage records")
        }
    }

    private static func request(
        method: String,
        path: String,
        body: ConfigValue?,
        config: AppConfig,
        configDir: URL
    ) throws -> ConfigValue {
        guard let port = MemorySnapshotService.serverPort(config: config, configDir: configDir),
            let url = HTTP.localURL(port: port, path: path)
        else {
            throw StorageAdminError.unreachable(
                MemorySnapshotService.serverPort(config: config, configDir: configDir) ?? 0
            )
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = StorageAdminContract.timeout
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try body.jsonData(pretty: false, sortedKeys: true)
        }
        let sessionConfig = makeSessionConfiguration()
        sessionConfig.timeoutIntervalForRequest = StorageAdminContract.timeout
        sessionConfig.timeoutIntervalForResource = StorageAdminContract.timeout
        let session = URLSession(configuration: sessionConfig)
        defer { session.finishTasksAndInvalidate() }
        let semaphore = DispatchSemaphore(value: 0)
        var status = 0
        var payload: ConfigValue?
        var failed = false
        session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            guard error == nil, let http = response as? HTTPURLResponse else {
                failed = true
                return
            }
            status = http.statusCode
            if let data {
                payload = try? ConfigValue.loadJSON(data)
            }
        }.resume()
        let waited = semaphore.wait(
            timeout: .now() + StorageAdminContract.timeout + 2
        )
        if failed || waited == .timedOut {
            throw StorageAdminError.unreachable(port)
        }
        guard (200..<300).contains(status), payload?["ok"]?.boolValue == true else {
            let detail = GatewayErrorEnvelope.message(from: payload ?? .null) ?? "HTTP \(status)"
            throw StorageAdminError.rejected(status, detail)
        }
        return payload ?? .null
    }
}
