import Foundation

/// HTTP client for the local MCP project tool server.
final class MCPClient {
    static let shared = MCPClient()

    private let session = URLSessionManager.shared.directSession
    private let decoder = JSONDecoder()

    /// Service address. **Read from MCPProcessManager on every access**, never
    /// frozen at init time: this used to derive the port independently
    /// (`configured > 0 ? configured : 9001`), forming a second derivation
    /// alongside MCPProcessManager's auto probe — when the configured value is 0
    /// (the default) and 9001 is occupied, the service actually listens on 9002
    /// while this still requested 9001, so every project search request failed.
    private var baseURL: String {
        HTTP.localBaseURL(port: MCPProcessManager.shared.currentPort)
    }

    private init() {}

    // MARK: - Gateway capabilities

    /// Read a page as Markdown through the gateway's local-first extractor.
    func readMarkdown(
        url: String,
        maxChars: Int = 0,
        useProxy: Bool = false,
        render: Bool = false,
        timeout: TimeInterval = 60
    ) async throws -> ReadResult {
        try await postJSON(
            "/api/read",
            body: ReadRequest(
                url: url, maxChars: maxChars, useProxy: useProxy, render: render
            ),
            timeout: timeout
        )
    }

    static func chatTransportTimeout(for timeout: TimeInterval, background: Bool) -> TimeInterval {
        let policy = background ? LLMRetryPolicy.background : LLMRetryPolicy.singleAttempt
        let retryDelay = policy.maxAttempts > 1 ? policy.delay(afterAttempt: 1) : 0
        return timeout * Double(policy.maxAttempts) + retryDelay + 30
    }

    /// Single-turn chat; business prompts stay on the host side.
    func chat(
        prompt: String,
        system: String = "",
        maxTokens: Int = 1024,
        timeout: TimeInterval = 120,
        disableThinking: Bool = false,
        extraBody: [String: ConfigValue] = [:],
        label: String = "host_chat",
        background: Bool = false
    ) async throws -> String {
        let result: ChatResult = try await postJSON(
            "/api/llm/chat",
            body: ChatRequest(
                prompt: prompt,
                system: system,
                maxTokens: maxTokens,
                timeout: timeout,
                disableThinking: disableThinking,
                extraBody: extraBody,
                label: label,
                background: background
            ),
            timeout: Self.chatTransportTimeout(for: timeout, background: background)
        )
        guard result.ok, let text = result.text else {
            throw MCPError.llmError(kind: result.kind, message: result.error ?? "chat failed")
        }
        return text
    }

    /// Clear the gateway process prompt cache after prompt overrides are saved.
    func reloadPrompts() async throws {
        let response: ReloadPromptsResponse = try await postJSON(
            GatewayPromptContract.reloadEndpoint,
            body: EmptyRequest(),
            timeout: 5
        )
        guard response.ok else {
            throw MCPError.serverError(200, response.error ?? "prompt reload failed")
        }
    }

    private struct ReloadPromptsResponse: Decodable {
        let ok: Bool
        let cleared: Int?
        let error: String?
    }

    // MARK: - Internal

    func qualityScoreBatch(
        _ items: [QualityScoreItem],
        profile: String = "default",
        maxChars: Int = 12000,
        reasonLanguage: String = "",
        timeout: TimeInterval = 180,
        filterTypes: [String] = []
    ) async throws -> QualityBatchResponse {
        try await postJSON(
            GatewayQualityContract.scoreBatchEndpoint,
            body: Self.qualityBatchBody(
                items: items,
                profile: profile,
                maxChars: maxChars,
                reasonLanguage: reasonLanguage,
                timeout: timeout,
                filterTypes: filterTypes
            ),
            timeout: timeout + 30
        )
    }

    static func qualityBatchBody(
        items: [QualityScoreItem],
        profile: String,
        maxChars: Int,
        reasonLanguage: String,
        timeout: TimeInterval,
        filterTypes: [String] = []
    ) -> QualityBatchRequest {
        QualityBatchRequest(
            items: items,
            profile: profile,
            maxChars: maxChars,
            reasonLanguage: reasonLanguage,
            timeout: timeout,
            filterTypes: filterTypes
        )
    }

    private func postJSON<T: Decodable>(
        _ endpoint: String,
        body: some Encodable,
        timeout: TimeInterval
    ) async throws -> T {
        try await send(
            endpoint,
            data: try JSONEncoder().encode(body),
            timeout: timeout
        )
    }

    private func send<T: Decodable>(
        _ endpoint: String,
        data: Data,
        timeout: TimeInterval
    ) async throws -> T {
        guard let url = URL(string: baseURL + endpoint) else {
            throw MCPError.invalidURL(endpoint)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        req.timeoutInterval = timeout

        let (body, response) = try await session.data(for: req)

        guard let httpResp = response as? HTTPURLResponse else {
            throw MCPError.invalidResponse
        }

        guard httpResp.statusCode == 200 else {
            let msg = GatewayErrorEnvelope.message(from: body) ?? "unknown"
            throw MCPError.serverError(httpResp.statusCode, msg)
        }

        return try decoder.decode(T.self, from: body)
    }
}

// MARK: - Request types

private struct EmptyRequest: Encodable {}

private struct ReadRequest: Encodable {
    let url: String
    let maxChars: Int
    let useProxy: Bool
    let render: Bool

    enum CodingKeys: String, CodingKey {
        case url, render
        case maxChars = "max_chars"
        case useProxy = "use_proxy"
    }
}

private struct ChatRequest: Encodable {
    let prompt: String
    let system: String
    let maxTokens: Int
    let timeout: TimeInterval
    let disableThinking: Bool
    let extraBody: [String: ConfigValue]
    let label: String
    let background: Bool

    enum CodingKeys: String, CodingKey {
        case prompt, system, timeout, label, background
        case maxTokens = "max_tokens"
        case disableThinking = "disable_thinking"
        case extraBody = "extra_body"
    }
}

struct QualityBatchRequest: Encodable {
    let items: [QualityScoreItem]
    let profile: String
    let maxChars: Int
    let reasonLanguage: String
    let timeout: TimeInterval
    let filterTypes: [String]

    enum CodingKeys: String, CodingKey {
        case items, profile, timeout
        case maxChars = "max_chars"
        case reasonLanguage = "reason_language"
        case filterTypes = "filter_types"
    }
}

// MARK: - Response types

struct ReadAttempt: Decodable {
    let tier: String?
    let status: String?
    let errorCode: String?
    let reason: String?
    let chars: Int?

    enum CodingKeys: String, CodingKey {
        case tier, status, reason, chars
        case errorCode = "error_code"
    }
}

struct ReadResult: Decodable {
    let ok: Bool
    let url: String?
    let title: String?
    let markdown: String?
    let chars: Int?
    let truncated: Bool?
    let tier: String?
    let warnings: [String]?
    let attempts: [ReadAttempt]?
    let errorCode: String?
    let message: String?
    let failureKind: String?
    let hint: String?

    enum CodingKeys: String, CodingKey {
        case ok, url, title, markdown, chars, truncated, tier, warnings, attempts, message, hint
        case errorCode = "error_code"
        case failureKind = "failure_kind"
    }
}

private struct ChatResult: Decodable {
    let ok: Bool
    let text: String?
    let error: String?
    let kind: String?
}

// MARK: - Quality scoring

struct QualityScoreItem: Encodable {
    let id: String
    let text: String
    let title: String
    let source: String
    var truncated: Bool = false
}

struct QualityDimensionScore: Decodable {
    let name: String
    let score: Double
    let weight: Double?
}

struct QualityScoreResult: Decodable {
    let id: String
    let ok: Bool
    let score: Double?
    let dimensions: [QualityDimensionScore]?
    let reasons: [String]?
    let deduction: String?
    let signals: [String]?
    let category: String?
    let kind: String?
    let types: [String]?
    let engine: String?
    let degraded: Bool?
    let truncated: Bool?
    let cached: Bool?
    let errorCode: String?
    let chars: Int?
    let elapsedMs: Int?
    let traceId: String?

    enum CodingKeys: String, CodingKey {
        case id, ok, score, dimensions, reasons, deduction, signals, category, kind, types, engine,
            degraded, truncated, cached, chars
        case errorCode = "error_code"
        case elapsedMs = "elapsed_ms"
        case traceId = "trace_id"
    }
}

struct QualityBatchResponse: Decodable {
    let ok: Bool
    let results: [QualityScoreResult]?
    let traceId: String?
    let errorCode: String?

    enum CodingKeys: String, CodingKey {
        case ok, results
        case traceId = "trace_id"
        case errorCode = "error_code"
    }
}

// MARK: - Errors

enum MCPError: Error, LocalizedError {
    case invalidURL(String)
    case invalidResponse
    case serverError(Int, String)
    case llmError(kind: String?, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let e):
            "Invalid URL: \(e)"
        case .invalidResponse:
            "Invalid server response"
        case .serverError(let code, let msg):
            "Server \(code): \(msg)"
        case .llmError(let kind, let message):
            kind.map { "LLM \($0): \(message)" } ?? "LLM error: \(message)"
        }
    }
}
