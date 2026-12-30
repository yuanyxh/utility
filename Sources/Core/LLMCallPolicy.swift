import Foundation

func elapsedMilliseconds(since start: Date) -> Int {
    max(0, Int(Date().timeIntervalSince(start) * 1000))
}

/// Protocol-agnostic LLM failure taxonomy shared by Swift clients.
public enum LLMFailureKind: String, Codable, Sendable {
    case unconfigured
    case timeoutRead = "timeout_read"
    case timeoutConnect = "timeout_connect"
    case timeoutWrite = "timeout_write"
    case timeoutPool = "timeout_pool"
    case connection
    case protocolViolation = "protocol"
    case cancelled
    case httpAuth = "http_auth"
    case httpQuota = "http_quota"
    case httpRateLimit = "http_rate_limit"
    case httpClient = "http_client"
    case httpServer = "http_server"
    case invalidResponse = "invalid_response"
    case empty
    case invalidURL = "invalid_url"
    case encodeFailed = "encode_failed"
    case unknown

    private static let retryableKinds = Set(GatewayPromptContract.llmRetryableKinds)

    public var isRetryable: Bool {
        Self.retryableKinds.contains(rawValue)
    }

    public static func from(httpStatus status: Int) -> LLMFailureKind {
        if GatewayPromptContract.llmHttpAuthStatuses.contains(status) {
            return .httpAuth
        }
        if GatewayPromptContract.llmHttpQuotaStatuses.contains(status) {
            return .httpQuota
        }
        if GatewayPromptContract.llmHttpRateLimitStatuses.contains(status) {
            return .httpRateLimit
        }
        if status >= GatewayPromptContract.llmHttpServerMinStatus,
            status <= GatewayPromptContract.llmHttpServerMaxStatus
        {
            return .httpServer
        }
        return LLMFailureKind(rawValue: GatewayPromptContract.llmHttpDefaultFailureKind) ?? .httpClient
    }
}

/// Bounded transient retry; total attempts never exceed two.
public struct LLMRetryPolicy: Equatable, Sendable {
    public static let maxAttemptsCap = GatewayPromptContract.llmMaxRetryAttempts
    public static let defaultBaseDelay: TimeInterval = GatewayPromptContract.llmRetryBaseDelay
    public static let singleAttempt = LLMRetryPolicy()
    public static let background = LLMRetryPolicy(maxAttempts: maxAttemptsCap)

    public let maxAttempts: Int
    public let baseDelay: TimeInterval

    public init(maxAttempts: Int = 1, baseDelay: TimeInterval = LLMRetryPolicy.defaultBaseDelay) {
        self.maxAttempts = min(max(1, maxAttempts), Self.maxAttemptsCap)
        self.baseDelay = max(0, baseDelay)
    }

    public func delay(afterAttempt attempt: Int) -> TimeInterval {
        guard attempt >= 1, baseDelay > 0 else { return 0 }
        return baseDelay * pow(2, Double(attempt - 1))
    }
}

/// Structured debug.log payload for LLM protocol calls.
struct LLMCallLogEvent: Encodable {
    let timestamp: String
    let msg: String
    let label: String
    let kind: String?
    let attempt: Int
    let attempts: Int
    let durationMs: Int
    let status: Int?
    let error: String?
    let delayMs: Int?
    let retryable: Bool?
    let tenantId: String
    let userId: String
    let scopeId: String
    let agentId: String

    enum CodingKeys: String, CodingKey {
        case timestamp, msg, label, kind, attempt, attempts, status, error, retryable
        case durationMs = "duration_ms"
        case delayMs = "delay_ms"
        case tenantId = "tenant_id"
        case userId = "user_id"
        case scopeId = "scope_id"
        case agentId = "agent_id"
    }
}

enum LLMCallLog {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        return formatter.string(from: date)
    }

    static func currentIdentity() -> (tenant: String, user: String, scope: String, agent: String) {
        let env = ProcessInfo.processInfo.environment
        let tenant =
            env[GatewayRuntimeContract.tenantIDEnv]?
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? env[GatewayRuntimeContract.tenantIDEnv]!
            : GatewayRuntimeContract.defaultTenantID
        let user =
            env[GatewayRuntimeContract.userIDEnv]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (tenant, user, "", "")
    }

    static func makeEvent(
        event: String,
        label: String,
        kind: LLMFailureKind? = nil,
        attempt: Int,
        attempts: Int,
        durationMs: Int,
        status: Int? = nil,
        error: String? = nil,
        delayMs: Int? = nil,
        tenantId: String = LLMCallLog.currentIdentity().tenant,
        userId: String = LLMCallLog.currentIdentity().user,
        scopeId: String = LLMCallLog.currentIdentity().scope,
        agentId: String = LLMCallLog.currentIdentity().agent,
        timestamp: String = LLMCallLog.timestamp(Date())
    ) -> LLMCallLogEvent {
        return LLMCallLogEvent(
            timestamp: timestamp,
            msg: event,
            label: label,
            kind: kind?.rawValue,
            attempt: attempt,
            attempts: attempts,
            durationMs: durationMs,
            status: status,
            error: error,
            delayMs: delayMs,
            retryable: kind.map { $0.isRetryable },
            tenantId: tenantId,
            userId: userId,
            scopeId: scopeId,
            agentId: agentId
        )
    }

    static func emit(
        event: String,
        label: String,
        kind: LLMFailureKind? = nil,
        attempt: Int,
        attempts: Int,
        durationMs: Int,
        status: Int? = nil,
        error: String? = nil,
        delayMs: Int? = nil,
        tenantId: String = LLMCallLog.currentIdentity().tenant,
        userId: String = LLMCallLog.currentIdentity().user,
        scopeId: String = LLMCallLog.currentIdentity().scope,
        agentId: String = LLMCallLog.currentIdentity().agent,
    ) {
        let payload = makeEvent(
            event: event,
            label: label,
            kind: kind,
            attempt: attempt,
            attempts: attempts,
            durationMs: durationMs,
            status: status,
            error: error,
            delayMs: delayMs,
            tenantId: tenantId,
            userId: userId,
            scopeId: scopeId,
            agentId: agentId
        )
        guard let data = try? encoder.encode(payload),
            let text = String(data: data, encoding: .utf8)
        else { return }
        debugLog("[llm] \(text)")
    }
}
