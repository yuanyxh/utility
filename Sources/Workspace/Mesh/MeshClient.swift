import Foundation

struct MeshCard: Codable, Equatable, Sendable {
    let id: String
    var name: String
    var kind: String
    var ownerGateway: String?
    var transport: String
    var endpoint: String
    var capabilities: [String]
    var status: String
    var startCommand: String?
    var startable: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, kind, transport, endpoint, capabilities, status, startable
        case ownerGateway = "owner_gateway"
        case startCommand = "start_command"
    }

    init(
        id: String,
        name: String,
        kind: String = GatewayMeshContract.hostKind,
        ownerGateway: String? = nil,
        transport: String = GatewayMeshContract.hostTransport,
        endpoint: String,
        capabilities: [String] = [GatewayMeshContract.hostCapability],
        status: String = ProtocolConventions.DomainStatus.MeshService.ready,
        startCommand: String? = nil,
        startable: Bool = true,
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.ownerGateway = ownerGateway
        self.transport = transport
        self.endpoint = endpoint
        self.capabilities = capabilities
        self.status = status
        self.startCommand = startCommand
        self.startable = startable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? GatewayMeshContract.hostKind
        ownerGateway = try c.decodeIfPresent(String.self, forKey: .ownerGateway)
        transport = try c.decodeIfPresent(String.self, forKey: .transport) ?? GatewayMeshContract.hostTransport
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? id
        capabilities = try c.decodeIfPresent([String].self, forKey: .capabilities) ?? []
        status =
            try c.decodeIfPresent(String.self, forKey: .status)
            ?? ProtocolConventions.DomainStatus.MeshService.ready
        startCommand = try c.decodeIfPresent(String.self, forKey: .startCommand)
        startable = try c.decodeIfPresent(Bool.self, forKey: .startable) ?? false
    }
}

struct MeshError: LocalizedError, Sendable {
    let code: String
    let message: String

    var errorDescription: String? { "\(code): \(message)" }
}

protocol MeshClientProtocol: Sendable {
    func register(_ card: MeshCard) async throws -> MeshCard
    func touch(serviceID: String, status: String?) async throws
    func deregister(serviceID: String) async throws
    func list() async throws -> [MeshCard]
}

struct MeshClient: MeshClientProtocol, Sendable {
    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL, session: URLSession? = nil) {
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 3
            configuration.timeoutIntervalForResource = 5
            self.session = URLSession(configuration: configuration)
        }
    }

    func register(_ card: MeshCard) async throws -> MeshCard {
        let body = MeshRegisterRequest(
            id: card.id,
            name: card.name,
            kind: card.kind,
            transport: card.transport,
            endpoint: card.endpoint,
            capabilities: card.capabilities,
            startCommand: card.startCommand,
            startable: card.startable
        )
        let data = try await postData(GatewayMeshContract.registerPath, body: body)
        guard let root = try? ConfigValue.loadJSON(data),
            let cardValue = root["card"],
            cardValue.objectValue != nil,
            let cardData = try? cardValue.jsonData(pretty: false, sortedKeys: false)
        else {
            throw MeshError(code: "invalid_response", message: "missing card")
        }
        return try JSONDecoder().decode(MeshCard.self, from: cardData)
    }

    func touch(serviceID: String, status: String? = nil) async throws {
        let body = MeshHeartbeatRequest(serviceID: serviceID, status: status)
        _ = try await postData(GatewayMeshContract.heartbeatPath, body: body)
    }

    func deregister(serviceID: String) async throws {
        let body = MeshDeregisterRequest(serviceID: serviceID)
        _ = try await postData(GatewayMeshContract.deregisterPath, body: body)
    }

    func list() async throws -> [MeshCard] {
        let request = URLRequest(
            url: baseURL.appendingPathComponent(GatewayMeshContract.servicesPath)
        )
        let data = try await send(request)
        guard let root = try? ConfigValue.loadJSON(data),
            let array = root["services"]?.arrayValue,
            array.allSatisfy({ $0.objectValue != nil }),
            let payload = try? ConfigValue.array(array).jsonData(
                pretty: false, sortedKeys: false
            )
        else { return [] }
        return try JSONDecoder().decode([MeshCard].self, from: payload)
    }

    func send(
        sender: String, recipient: String, kind: String, text: String,
        replyTo: String? = nil,
    ) async throws -> String {
        let message = MeshMessageBody(
            sender: sender,
            recipient: recipient,
            kind: kind,
            payload: MeshSendPayload(text: text),
            replyTo: (replyTo?.isEmpty ?? true) ? nil : replyTo
        )
        let data = try await postData(
            GatewayMeshContract.sendPath, body: MeshSendRequest(message: message)
        )
        guard let root = try? ConfigValue.loadJSON(data) else { return "" }
        return root["message_id"]?.stringValue ?? ""
    }

    private func postData<Body: Encodable>(_ path: String, body: Body) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MeshError(code: "no_response", message: "missing HTTP response")
        }
        let envelope = try? JSONDecoder().decode(MeshErrorEnvelope.self, from: data)
        guard http.statusCode < 400, envelope?.ok != false else {
            let code = envelope?.errorCode ?? "http_\(http.statusCode)"
            throw MeshError(code: code, message: envelope?.detail ?? "")
        }
        return data
    }
}

struct MeshErrorEnvelope: Decodable, Equatable {
    let ok: Bool?
    let errorCode: String?
    let detail: String?

    enum CodingKeys: String, CodingKey {
        case ok, detail
        case errorCode = "error_code"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        errorCode = try? c.decodeIfPresent(String.self, forKey: .errorCode)
        detail = try? c.decodeIfPresent(String.self, forKey: .detail)
    }
}

private struct MeshRegisterRequest: Encodable {
    let id: String
    let name: String
    let kind: String
    let transport: String
    let endpoint: String
    let capabilities: [String]
    let startCommand: String?
    let startable: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, kind, transport, endpoint, capabilities, startable
        case startCommand = "start_command"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(transport, forKey: .transport)
        try c.encode(endpoint, forKey: .endpoint)
        try c.encode(capabilities, forKey: .capabilities)
        if let startCommand {
            try c.encode(startCommand, forKey: .startCommand)
        } else {
            try c.encodeNil(forKey: .startCommand)
        }
        try c.encode(startable, forKey: .startable)
    }
}

private struct MeshHeartbeatRequest: Encodable {
    let serviceID: String
    let status: String?

    enum CodingKeys: String, CodingKey {
        case status
        case serviceID = "service_id"
    }
}

private struct MeshDeregisterRequest: Encodable {
    let serviceID: String

    enum CodingKeys: String, CodingKey {
        case serviceID = "service_id"
    }
}

private struct MeshSendPayload: Encodable {
    let text: String
}

private struct MeshMessageBody: Encodable {
    let sender: String
    let recipient: String
    let kind: String
    let payload: MeshSendPayload
    let replyTo: String?

    enum CodingKeys: String, CodingKey {
        case sender, recipient, kind, payload
        case replyTo = "reply_to"
    }
}

private struct MeshSendRequest: Encodable {
    let message: MeshMessageBody
}
