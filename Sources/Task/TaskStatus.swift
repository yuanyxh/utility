import Foundation

public struct TaskStatusSnapshot: Codable, Equatable, Sendable {
    public var task: String
    public var status: String
    public var enabled: Bool
    public var lastStartedAt: String?
    public var lastFinishedAt: String?
    public var lastDurationMs: Int?
    public var lastError: String
    public var lastTraceId: String?
    public var lastResult: [String: String]
    public var nextRunAt: String?
    public var intervalSeconds: Double?

    enum CodingKeys: String, CodingKey {
        case task, status, enabled
        case lastStartedAt = "last_started_at"
        case lastFinishedAt = "last_finished_at"
        case lastDurationMs = "last_duration_ms"
        case lastError = "last_error"
        case lastTraceId = "last_trace_id"
        case lastResult = "last_result"
        case nextRunAt = "next_run_at"
        case intervalSeconds = "interval_seconds"
    }

    public static let fieldNames = [
        "task", "status", "enabled", "last_started_at", "last_finished_at",
        "last_duration_ms", "last_error", "last_trace_id", "last_result",
        "next_run_at", "interval_seconds",
    ]

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(task, forKey: .task)
        try container.encode(status, forKey: .status)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(lastStartedAt, forKey: .lastStartedAt)
        try container.encode(lastFinishedAt, forKey: .lastFinishedAt)
        try container.encode(lastDurationMs, forKey: .lastDurationMs)
        try container.encode(lastError, forKey: .lastError)
        try container.encode(lastTraceId, forKey: .lastTraceId)
        try container.encode(lastResult, forKey: .lastResult)
        try container.encode(nextRunAt, forKey: .nextRunAt)
        try container.encode(intervalSeconds, forKey: .intervalSeconds)
    }

    public static func initial(task: String, enabled: Bool) -> TaskStatusSnapshot {
        TaskStatusSnapshot(
            task: task,
            status: enabled
                ? ProtocolConventions.DomainStatus.ScheduleRunStatus.idle
                : ProtocolConventions.DomainStatus.ScheduleRunStatus.disabled,
            enabled: enabled,
            lastStartedAt: nil,
            lastFinishedAt: nil,
            lastDurationMs: nil,
            lastError: "",
            lastTraceId: nil,
            lastResult: [:],
            nextRunAt: nil,
            intervalSeconds: nil,
        )
    }
}
