import CryptoKit
import Darwin
import Foundation

protocol PythonHealthProbe: Sendable {
    func checkSync(service: String?) -> Bool
    func checkAsync(service: String?) async -> Bool
}

struct HTTPPythonHealthProbe: PythonHealthProbe {
    let port: @Sendable () -> Int
    let path: String

    init(port: @escaping @Sendable () -> Int, path: String = GatewayRuntimeContract.healthPath) {
        self.port = port
        self.path = path
    }

    func checkSync(service: String?) -> Bool {
        guard let data = syncHTTPGet(port: port(), path: path, timeout: 2.0) else {
            return false
        }
        return isHealthyBody(data, service: service)
    }

    func checkAsync(service: String?) async -> Bool {
        guard let url = HTTP.localURL(port: port(), path: path) else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2.0
        do {
            let (data, _) = try await URLSessionManager.shared.directSession.data(for: request)
            return isHealthyBody(data, service: service)
        } catch {
            return false
        }
    }

    private func syncHTTPGet(port: Int, path: String, timeout: TimeInterval) -> Data? {
        guard port > 0, port <= 65535 else { return nil }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(
            tv_sec: Int(timeout),
            tv_usec: Int32((timeout - floor(timeout)) * 1_000_000)
        )
        let tvSize = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, tvSize)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, tvSize)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return nil }
        let request = "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n"
        let bytes = Array(request.utf8)
        var offset = 0
        while offset < bytes.count {
            let sent = bytes.withUnsafeBytes { raw in
                send(fd, raw.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            }
            if sent <= 0 { return nil }
            offset += sent
        }
        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while response.count <= 1_000_000 {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count <= 0 { break }
            response.append(buffer, count: count)
        }
        guard let separator = response.range(of: Data([13, 10, 13, 10])) else {
            return nil
        }
        return response.subdata(in: separator.upperBound..<response.endIndex)
    }
}

struct UDSPythonHealthProbe: PythonHealthProbe {
    let socketPath: @Sendable () -> String?
    let tenant: @Sendable () -> UnixSocketIPC.Tenant
    let timeout: TimeInterval

    init(
        socketPath: @escaping @Sendable () -> String?,
        tenant: @escaping @Sendable () -> UnixSocketIPC.Tenant = { .local() },
        timeout: TimeInterval = 2.0
    ) {
        self.socketPath = socketPath
        self.tenant = tenant
        self.timeout = timeout
    }

    func checkSync(service: String?) -> Bool {
        guard let path = socketPath(), !path.isEmpty else { return false }
        guard
            let result = UnixSocketIPC.request(
                socketPath: path, method: "health", params: [:],
                tenant: tenant(), timeout: timeout
            )
        else { return false }
        guard let data = try? result.jsonData(pretty: false, sortedKeys: true) else {
            return false
        }
        return isHealthyBody(data, service: service)
    }

    func checkAsync(service: String?) async -> Bool {
        await Task.detached { [self] in checkSync(service: service) }.value
    }
}

enum UnixSocketIPC {
    struct Tenant: Sendable {
        let tenantID: String
        let userID: String
        let root: String

        static func local(root: String = AppPaths.configDir.path) -> Tenant {
            Tenant(
                tenantID: GatewayRuntimeContract.defaultTenantID,
                userID: NSUserName(),
                root: root
            )
        }

        var personalScopeID: String {
            Self.personalScopeID(tenantID: tenantID, userID: userID)
        }

        var readableScopeIDs: [String] {
            var scopes = [Self.tenantScopeID(tenantID)]
            if tenantID != "local" { scopes.append(Self.publicScopeID(tenantID)) }
            let personal = personalScopeID
            if !scopes.contains(personal) { scopes.append(personal) }
            return scopes
        }

        private static func slug(_ raw: String) -> String {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(
                    of: "[^A-Za-z0-9._-]+", with: "_", options: .regularExpression
                )
                .trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
            return String(cleaned.prefix(64))
        }

        private static func hex(_ digest: Insecure.SHA1.Digest) -> String {
            digest.map { String(format: "%02x", $0) }.joined()
        }

        private static func tenantToken(_ tenantID: String) -> String {
            tenantID
        }

        static func tenantScopeID(_ tenantID: String) -> String {
            "tenant:\(tenantToken(tenantID))"
        }

        static func publicScopeID(_ tenantID: String) -> String {
            "tenant_public:\(tenantToken(tenantID))"
        }

        static func personalScopeID(tenantID: String, userID: String) -> String {
            let raw = userID.trimmingCharacters(in: .whitespacesAndNewlines)
            let slug = slug(raw)
            if slug.isEmpty {
                let digest = hex(
                    Insecure.SHA1.hash(data: Data("\(tenantID)\0\(raw)".utf8)))
                return "personal:anon-\(digest.prefix(12))"
            }
            if slug == raw {
                return tenantID == "local" ? "personal:\(slug)" : "personal:\(tenantID):\(slug)"
            }
            let digest = hex(Insecure.SHA1.hash(data: Data(raw.utf8)))
            return "personal:\(tenantToken(tenantID)):\(slug)-\(digest.prefix(8))"
        }
    }

    static let maxFrameBytes = 8 * 1024 * 1024

    static func request(
        socketPath: String,
        method: String,
        params: [String: ConfigValue],
        tenant: Tenant,
        timeout: TimeInterval
    ) -> ConfigValue? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        applyTimeout(fd: fd, seconds: timeout)
        guard connect(fd: fd, path: socketPath) else { return nil }
        let requestID = UUID().uuidString
        let scopes = tenant.readableScopeIDs
        let activeScope = tenant.personalScopeID
        let frame: ConfigValue = .object([
            "type": .string("request"),
            "request_id": .string(requestID),
            "trace_id": .string("swift-\(requestID.prefix(8))"),
            "tenant": .object([
                "tenant_id": .string(tenant.tenantID),
                "user_id": .string(tenant.userID),
                "root": .string(tenant.root),
                "principal": .object([
                    "tenant_id": .string(tenant.tenantID),
                    "user_id": .string(tenant.userID),
                    "agent_id": .string(""),
                    "actor_id": .string(""),
                    "run_id": .string(""),
                    "roles": .array([]),
                    "readable_scope_ids": .array(scopes.map { .string($0) }),
                    "active_scope_id": .string(activeScope),
                    "issuer": .string(""),
                    "token_id": .string(""),
                    "mode": .string("local"),
                ]),
                "scope": .object([
                    "tenant_id": .string(tenant.tenantID),
                    "scope_id": .string(activeScope),
                    "user_id": .string(tenant.userID),
                ]),
            ]),
            "method": .string(method),
            "params": .object(params),
            "deadline_ms": .int(Int(timeout * 1000)),
        ])
        guard let data = try? frame.jsonData(pretty: false, sortedKeys: true) else {
            return nil
        }
        let header = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
        guard writeAll(fd: fd, data: header + data) else { return nil }
        while true {
            guard let lengthData = readExactly(fd: fd, count: 4) else { return nil }
            let length = lengthData.withUnsafeBytes {
                $0.loadUnaligned(as: UInt32.self).byteSwapped
            }
            guard length > 0, Int(length) <= maxFrameBytes else { return nil }
            guard let body = readExactly(fd: fd, count: Int(length)),
                let object = try? ConfigValue.loadJSON(body)
            else { return nil }
            let type = object["type"]?.stringValue
            if type == "response" { return object["result"] ?? .null }
            if type == "error" { return nil }
        }
    }

    private static func applyTimeout(fd: Int32, seconds: TimeInterval) {
        var timeout = timeval(
            tv_sec: Int(seconds),
            tv_usec: Int32((seconds - floor(seconds)) * 1_000_000)
        )
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size)
    }

    private static func connect(fd: Int32, path: String) -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !bytes.isEmpty, bytes.count < capacity else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            destination.copyBytes(from: bytes)
            destination[bytes.count] = 0
        }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }

    private static func writeAll(fd: Int32, data: Data) -> Bool {
        var offset = 0
        let bytes = [UInt8](data)
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { raw in
                send(fd, raw.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            }
            if written <= 0 { return false }
            offset += written
        }
        return true
    }

    private static func readExactly(fd: Int32, count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let readCount = buffer.withUnsafeMutableBytes { raw in
                recv(fd, raw.baseAddress!.advanced(by: offset), count - offset, 0)
            }
            if readCount <= 0 { return nil }
            offset += readCount
        }
        return Data(buffer)
    }
}
