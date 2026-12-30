import Foundation

// MARK: - Request

public struct OpenAIChatRequest: Codable {
    public let model: String
    public let messages: [Message]
    public let temperature: Double?
    public let topP: Double?
    public let maxTokens: Int?
    public let stop: [String]?
    public let thinking: ThinkingConfig?
    public let reasoningEffort: String?
    public let presencePenalty: Double?
    public let frequencyPenalty: Double?
    public let stream: Bool

    public struct Message: Codable {
        public let role: String
        public let content: String

        public init(role: String, content: String) {
            self.role = role
            self.content = content
        }
    }

    public struct ThinkingConfig: Codable {
        public let type: String

        public init(type: String) {
            self.type = type
        }
    }

    public init(
        model: String,
        messages: [Message],
        temperature: Double? = nil,
        topP: Double? = nil,
        maxTokens: Int? = nil,
        stop: [String]? = nil,
        thinking: ThinkingConfig? = nil,
        reasoningEffort: String? = nil,
        presencePenalty: Double? = nil,
        frequencyPenalty: Double? = nil,
        stream: Bool = false,
    ) {
        self.model = model
        self.messages = messages
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.stop = stop
        self.thinking = thinking
        self.reasoningEffort = reasoningEffort
        self.presencePenalty = presencePenalty
        self.frequencyPenalty = frequencyPenalty
        self.stream = stream
    }

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature, stop, thinking, stream
        case topP = "top_p"
        case maxTokens = "max_tokens"
        case reasoningEffort = "reasoning_effort"
        case presencePenalty = "presence_penalty"
        case frequencyPenalty = "frequency_penalty"
    }
}

// MARK: - Response

public struct OpenAIChatResponse: Codable {
    public let id: String?
    public let model: String?
    public let choices: [Choice]

    public struct Choice: Codable {
        public let index: Int?
        public let message: Message
        public let finishReason: String?

        public struct Message: Codable {
            public let role: String?
            public let content: String?
            public let reasoningContent: String?

            enum CodingKeys: String, CodingKey {
                case role, content
                case reasoningContent = "reasoning_content"
            }
        }

        enum CodingKeys: String, CodingKey {
            case index, message
            case finishReason = "finish_reason"
        }
    }
}

// MARK: - Client

public final class OpenAIClient {
    private let session: URLSession
    private let headers: [String: String]
    private let timeout: TimeInterval

    /// timeout: read from config; 0 = use the default value (`ConfigDefaults.defaultAITimeout`)
    public convenience init(headers: [String: String] = [:], timeout: TimeInterval = 0) {
        self.init(
            headers: headers,
            timeout: timeout,
            session: URLSessionManager.shared.session,
        )
    }

    init(headers: [String: String] = [:], timeout: TimeInterval = 0, session: URLSession) {
        self.headers = headers
        self.timeout = timeout > 0 ? timeout : ConfigDefaults.defaultAITimeout
        self.session = session
    }

    // MARK: - Request builder

    private func makeURLRequest(_ req: OpenAIChatRequest, baseURL: String) throws -> URLRequest {
        guard let url = URL(string: baseURL)?.appendingPathComponent("chat/completions") else {
            throw OpenAIError.invalidURL
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        urlRequest.timeoutInterval = timeout

        let encoder = JSONEncoder()
        #if DEBUG
            encoder.outputFormatting = .sortedKeys
        #endif
        urlRequest.httpBody = try encoder.encode(req)
        return urlRequest
    }

    // MARK: - Callback

    @discardableResult
    public func chat(
        request req: OpenAIChatRequest,
        baseURL: String,
        label: String = "openai_chat",
        retryPolicy: LLMRetryPolicy = .singleAttempt,
        completion: @escaping (Result<OpenAIChatResponse, Error>) -> Void,
    ) -> URLSessionDataTask? {
        let urlRequest: URLRequest
        do {
            urlRequest = try makeURLRequest(req, baseURL: baseURL)
        } catch {
            let failure = OpenAIError.normalize(error)
            LLMCallLog.emit(
                event: "llm_call_failed",
                label: label,
                kind: failure.kind,
                attempt: 1,
                attempts: retryPolicy.maxAttempts,
                durationMs: 0,
                status: failure.statusCode,
                error: failure.logMessage,
                tenantId: LLMCallLog.currentIdentity().tenant,
                userId: LLMCallLog.currentIdentity().user,
                scopeId: LLMCallLog.currentIdentity().scope,
                agentId: LLMCallLog.currentIdentity().agent,
            )
            completion(.failure(failure))
            return nil
        }
        return performCallback(
            urlRequest: urlRequest,
            label: label,
            retryPolicy: retryPolicy,
            attempt: 1,
            started: Date(),
            completion: completion,
        )
    }

    private func performCallback(
        urlRequest: URLRequest,
        label: String,
        retryPolicy: LLMRetryPolicy,
        attempt: Int,
        started: Date,
        completion: @escaping (Result<OpenAIChatResponse, Error>) -> Void,
    ) -> URLSessionDataTask? {
        let task = session.dataTask(with: urlRequest) { data, response, error in
            let result: Result<OpenAIChatResponse, OpenAIError>
            if let error {
                result = .failure(OpenAIError.normalize(error))
            } else if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode != 200 {
                    let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    result = .failure(.httpError(httpResponse.statusCode, body))
                } else if let data {
                    do {
                        result = .success(try JSONDecoder().decode(OpenAIChatResponse.self, from: data))
                    } catch {
                        result = .failure(.decodeFailed(error, data))
                    }
                } else {
                    result = .failure(.emptyData)
                }
            } else {
                result = .failure(.invalidResponse)
            }

            switch result {
            case .success(let response):
                LLMCallLog.emit(
                    event: "llm_call_ok",
                    label: label,
                    attempt: attempt,
                    attempts: retryPolicy.maxAttempts,
                    durationMs: elapsedMilliseconds(since: started),

                    tenantId: LLMCallLog.currentIdentity().tenant,
                    userId: LLMCallLog.currentIdentity().user,
                    scopeId: LLMCallLog.currentIdentity().scope,
                    agentId: LLMCallLog.currentIdentity().agent, )
                completion(.success(response))
            case .failure(let failure):
                self.handleCallbackFailure(
                    failure,
                    urlRequest: urlRequest,
                    label: label,
                    retryPolicy: retryPolicy,
                    attempt: attempt,
                    started: started,
                    completion: completion,
                )
            }
        }
        task.resume()
        return task
    }

    private func handleCallbackFailure(
        _ failure: OpenAIError,
        urlRequest: URLRequest,
        label: String,
        retryPolicy: LLMRetryPolicy,
        attempt: Int,
        started: Date,
        completion: @escaping (Result<OpenAIChatResponse, Error>) -> Void,
    ) {
        let duration = elapsedMilliseconds(since: started)
        if attempt < retryPolicy.maxAttempts, failure.kind.isRetryable {
            let delay = retryPolicy.delay(afterAttempt: attempt)
            LLMCallLog.emit(
                event: "llm_call_retry",
                label: label,
                kind: failure.kind,
                attempt: attempt,
                attempts: retryPolicy.maxAttempts,
                durationMs: duration,
                status: failure.statusCode,
                error: failure.logMessage,
                delayMs: Int(delay * 1000),

                tenantId: LLMCallLog.currentIdentity().tenant,
                userId: LLMCallLog.currentIdentity().user,
                scopeId: LLMCallLog.currentIdentity().scope,
                agentId: LLMCallLog.currentIdentity().agent, )
            let retry = { [self] in
                _ = self.performCallback(
                    urlRequest: urlRequest,
                    label: label,
                    retryPolicy: retryPolicy,
                    attempt: attempt + 1,
                    started: started,
                    completion: completion,
                )
            }
            if delay > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: retry)
            } else {
                DispatchQueue.global().async(execute: retry)
            }
            return
        }
        LLMCallLog.emit(
            event: "llm_call_failed",
            label: label,
            kind: failure.kind,
            attempt: attempt,
            attempts: retryPolicy.maxAttempts,
            durationMs: duration,
            status: failure.statusCode,
            error: failure.logMessage,
            tenantId: LLMCallLog.currentIdentity().tenant,
            userId: LLMCallLog.currentIdentity().user,
            scopeId: LLMCallLog.currentIdentity().scope,
            agentId: LLMCallLog.currentIdentity().agent,
        )
        completion(.failure(failure))
    }

    // MARK: - Async

    public func chat(
        request req: OpenAIChatRequest,
        baseURL: String,
        label: String = "openai_chat",
        retryPolicy: LLMRetryPolicy = .singleAttempt,
    ) async throws -> OpenAIChatResponse {
        let urlRequest: URLRequest
        do {
            urlRequest = try makeURLRequest(req, baseURL: baseURL)
        } catch {
            let failure = OpenAIError.normalize(error)
            LLMCallLog.emit(
                event: "llm_call_failed",
                label: label,
                kind: failure.kind,
                attempt: 1,
                attempts: retryPolicy.maxAttempts,
                durationMs: 0,
                status: failure.statusCode,
                error: failure.logMessage,
                tenantId: LLMCallLog.currentIdentity().tenant,
                userId: LLMCallLog.currentIdentity().user,
                scopeId: LLMCallLog.currentIdentity().scope,
                agentId: LLMCallLog.currentIdentity().agent,
            )
            throw failure
        }
        let started = Date()
        var attempt = 1
        while true {
            do {
                let (data, response) = try await session.data(for: urlRequest)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw OpenAIError.invalidResponse
                }
                guard httpResponse.statusCode == 200 else {
                    let body = String(data: data, encoding: .utf8) ?? ""
                    throw OpenAIError.httpError(httpResponse.statusCode, body)
                }
                let decoded: OpenAIChatResponse
                do {
                    decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
                } catch {
                    throw OpenAIError.decodeFailed(error, data)
                }
                LLMCallLog.emit(
                    event: "llm_call_ok",
                    label: label,
                    attempt: attempt,
                    attempts: retryPolicy.maxAttempts,
                    durationMs: elapsedMilliseconds(since: started),

                    tenantId: LLMCallLog.currentIdentity().tenant,
                    userId: LLMCallLog.currentIdentity().user,
                    scopeId: LLMCallLog.currentIdentity().scope,
                    agentId: LLMCallLog.currentIdentity().agent, )
                return decoded
            } catch {
                let failure = OpenAIError.normalize(error)
                let duration = elapsedMilliseconds(since: started)
                if attempt < retryPolicy.maxAttempts, failure.kind.isRetryable {
                    let delay = retryPolicy.delay(afterAttempt: attempt)
                    LLMCallLog.emit(
                        event: "llm_call_retry",
                        label: label,
                        kind: failure.kind,
                        attempt: attempt,
                        attempts: retryPolicy.maxAttempts,
                        durationMs: duration,
                        status: failure.statusCode,
                        error: failure.logMessage,
                        delayMs: Int(delay * 1000),

                        tenantId: LLMCallLog.currentIdentity().tenant,
                        userId: LLMCallLog.currentIdentity().user,
                        scopeId: LLMCallLog.currentIdentity().scope,
                        agentId: LLMCallLog.currentIdentity().agent, )
                    if delay > 0 {
                        do {
                            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        } catch {
                            throw OpenAIError.cancelled
                        }
                    }
                    attempt += 1
                    continue
                }
                LLMCallLog.emit(
                    event: "llm_call_failed",
                    label: label,
                    kind: failure.kind,
                    attempt: attempt,
                    attempts: retryPolicy.maxAttempts,
                    durationMs: duration,
                    status: failure.statusCode,
                    error: failure.logMessage,
                    tenantId: LLMCallLog.currentIdentity().tenant,
                    userId: LLMCallLog.currentIdentity().user,
                    scopeId: LLMCallLog.currentIdentity().scope,
                    agentId: LLMCallLog.currentIdentity().agent,
                )
                throw failure
            }
        }
    }

    // MARK: - Stream

    /// SSE streaming chat — invokes onToken for each content delta received
    @discardableResult
    public func stream(
        request req: OpenAIChatRequest,
        baseURL: String,
        label: String = "openai_chat",
        onToken: @escaping (String) -> Void,
        onComplete: @escaping (Result<Void, Error>) -> Void,
    ) -> URLSessionDataTask? {
        let urlRequest: URLRequest
        do {
            urlRequest = try makeURLRequest(req, baseURL: baseURL)
        } catch {
            let failure = OpenAIError.normalize(error)
            LLMCallLog.emit(
                event: "llm_call_failed",
                label: label,
                kind: failure.kind,
                attempt: 1,
                attempts: 1,
                durationMs: 0,
                status: failure.statusCode,
                error: failure.logMessage,
                tenantId: LLMCallLog.currentIdentity().tenant,
                userId: LLMCallLog.currentIdentity().user,
                scopeId: LLMCallLog.currentIdentity().scope,
                agentId: LLMCallLog.currentIdentity().agent,
            )
            onComplete(.failure(failure))
            return nil
        }

        let parser = SSEParser()
        let delegate = StreamDelegate(
            parser: parser,
            label: label,
            started: Date(),
            onToken: onToken,
            onComplete: onComplete,
        )
        let streamConfig = URLSessionManager.shared.session.configuration.copy() as! URLSessionConfiguration
        let streamSession = URLSession(
            configuration: streamConfig,
            delegate: delegate,
            delegateQueue: nil,
        )
        let task = streamSession.dataTask(with: urlRequest)
        // Retain the session reference to prevent the session from being released early
        delegate.session = streamSession
        task.resume()
        return task
    }

    // MARK: - Stream Delegate

    private final class StreamDelegate: NSObject, URLSessionDataDelegate {
        private let parser: SSEParser
        private let label: String
        private let started: Date
        private let onToken: (String) -> Void
        private let onComplete: (Result<Void, Error>) -> Void
        private var hasCompleted = false
        /// Retain the streamSession reference to prevent it from releasing while running
        var session: URLSession?

        init(
            parser: SSEParser,
            label: String,
            started: Date,
            onToken: @escaping (String) -> Void,
            onComplete: @escaping (Result<Void, Error>) -> Void,
        ) {
            self.parser = parser
            self.label = label
            self.started = started
            self.onToken = onToken
            self.onComplete = onComplete
        }

        func urlSession(
            _: URLSession,
            dataTask _: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void,
        ) {
            guard let httpResponse = response as? HTTPURLResponse else {
                complete(.failure(OpenAIError.invalidResponse))
                completionHandler(.cancel)
                return
            }
            guard httpResponse.statusCode == 200 else {
                complete(.failure(OpenAIError.httpError(httpResponse.statusCode, "")))
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_: URLSession, dataTask _: URLSessionDataTask, didReceive data: Data) {
            parser.feed(
                data, onToken: onToken,
                onComplete: { [weak self] in
                    self?.complete(.success(()))
                },
            )
        }

        func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                complete(.failure(OpenAIError.normalize(error)))
                return
            }
            if !hasCompleted {
                parser.flush(
                    onToken: onToken,
                    onComplete: { [weak self] in
                        self?.complete(.success(()))
                    })
            }
            complete(.success(()))
        }

        private func complete(_ result: Result<Void, Error>) {
            guard !hasCompleted else { return }
            hasCompleted = true
            switch result {
            case .success:
                LLMCallLog.emit(
                    event: "llm_call_ok",
                    label: label,
                    attempt: 1,
                    attempts: 1,
                    durationMs: elapsedMilliseconds(since: started),

                    tenantId: LLMCallLog.currentIdentity().tenant,
                    userId: LLMCallLog.currentIdentity().user,
                    scopeId: LLMCallLog.currentIdentity().scope,
                    agentId: LLMCallLog.currentIdentity().agent, )
                onComplete(.success(()))
            case .failure(let error):
                let failure = OpenAIError.normalize(error)
                LLMCallLog.emit(
                    event: "llm_call_failed",
                    label: label,
                    kind: failure.kind,
                    attempt: 1,
                    attempts: 1,
                    durationMs: elapsedMilliseconds(since: started),
                    status: failure.statusCode,
                    error: failure.logMessage,

                    tenantId: LLMCallLog.currentIdentity().tenant,
                    userId: LLMCallLog.currentIdentity().user,
                    scopeId: LLMCallLog.currentIdentity().scope,
                    agentId: LLMCallLog.currentIdentity().agent, )
                onComplete(.failure(failure))
            }
            session?.invalidateAndCancel()
            session = nil
        }
    }
}

// MARK: - Errors

public enum OpenAIError: Error, LocalizedError {
    case invalidURL
    case invalidResponse
    case emptyData
    case httpError(Int, String)
    case encodeFailed(Error)
    case decodeFailed(Error, Data)
    case timeout
    case transport(String)
    case cancelled
    case unknown(String)

    public var kind: LLMFailureKind {
        switch self {
        case .invalidURL:
            return .invalidURL
        case .invalidResponse:
            return .invalidResponse
        case .emptyData:
            return .empty
        case .httpError(let code, _):
            return LLMFailureKind.from(httpStatus: code)
        case .encodeFailed:
            return .encodeFailed
        case .decodeFailed:
            return .invalidResponse
        case .timeout:
            return .timeoutRead
        case .transport:
            return .connection
        case .cancelled:
            return .cancelled
        case .unknown:
            return .unknown
        }
    }

    public var isRetryable: Bool {
        kind.isRetryable
    }

    public var statusCode: Int? {
        if case .httpError(let code, _) = self {
            return code
        }
        return nil
    }

    var logMessage: String {
        switch self {
        case .httpError(let code, _):
            return "HTTP \(code)"
        case .timeout:
            return "timeout"
        case .cancelled:
            return "cancelled"
        case .invalidURL:
            return "invalid_url"
        case .invalidResponse:
            return "invalid_response"
        case .emptyData:
            return "empty_data"
        case .encodeFailed(let error), .decodeFailed(let error, _):
            return error.localizedDescription
        case .transport(let message), .unknown(let message):
            return message
        }
    }

    public static func normalize(_ error: Error) -> OpenAIError {
        if let existing = error as? OpenAIError {
            return existing
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return .timeout
            case .cancelled:
                return .cancelled
            default:
                return .transport(urlError.localizedDescription)
            }
        }
        return .unknown(error.localizedDescription)
    }

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L10n.Error.invalidURL
        case .invalidResponse:
            return L10n.Error.invalidResponse
        case .emptyData:
            return L10n.Error.emptyResponse
        case .httpError(let code, let body):
            return "HTTP \(code): \(body.prefix(200))"
        case .encodeFailed(let error):
            return L10n.Error.encodeFailed(message: error.localizedDescription)
        case .decodeFailed(let error, let data):
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            return L10n.Error.parseFailed(message: "\(error.localizedDescription)\n\(preview)")
        case .timeout, .cancelled:
            return L10n.Error.apiFailed
        case .transport(let message), .unknown(let message):
            return message
        }
    }
}
