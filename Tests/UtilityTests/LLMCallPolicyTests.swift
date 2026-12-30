import XCTest

@testable import utility

private final class StubState {
    private let lock = NSLock()
    private var count = 0
    var respond: (Int) -> (HTTPURLResponse?, Data?, Error?) = { _ in (nil, nil, nil) }

    func next() -> (HTTPURLResponse?, Data?, Error?) {
        lock.lock()
        count += 1
        let current = count
        let handler = respond
        lock.unlock()
        return handler(current)
    }

    var requests: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func reset() {
        lock.lock()
        count = 0
        lock.unlock()
    }
}

private final class StubURLProtocol: URLProtocol {
    static let state = StubState()

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let (response, data, error) = Self.state.next()
        if let error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        if let response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        if let data {
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class LLMCallPolicyTests: XCTestCase {
    private let successBody = Data(
        """
        {"choices":[{"message":{"role":"assistant","content":"ok"},"finish_reason":"stop"}]}
        """.utf8
    )

    private func response(_ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://example.invalid/v1/chat/completions")!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
    }

    private func client() -> OpenAIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return OpenAIClient(
            headers: ["X-Test": "1"],
            timeout: 5,
            session: URLSession(configuration: config)
        )
    }

    private func request() -> OpenAIChatRequest {
        OpenAIChatRequest(model: "m", messages: [.init(role: "user", content: "hi")])
    }

    override func setUp() {
        super.setUp()
        StubURLProtocol.state.reset()
        StubURLProtocol.state.respond = { _ in (nil, nil, nil) }
    }

    private struct AnyKey: CodingKey {
        let stringValue: String
        let intValue: Int?

        init(_ string: String) {
            stringValue = string
            intValue = nil
        }

        init?(stringValue: String) {
            self.stringValue = stringValue
            intValue = nil
        }

        init?(intValue: Int) {
            return nil
        }
    }

    private struct LogPayload: Decodable {
        let keys: [String]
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

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: AnyKey.self)
            keys = container.allKeys.map(\.stringValue).sorted()
            timestamp = try container.decode(String.self, forKey: AnyKey("timestamp"))
            msg = try container.decode(String.self, forKey: AnyKey("msg"))
            label = try container.decode(String.self, forKey: AnyKey("label"))
            kind = try container.decodeIfPresent(String.self, forKey: AnyKey("kind"))
            attempt = try container.decode(Int.self, forKey: AnyKey("attempt"))
            attempts = try container.decode(Int.self, forKey: AnyKey("attempts"))
            durationMs = try container.decode(Int.self, forKey: AnyKey("duration_ms"))
            status = try container.decodeIfPresent(Int.self, forKey: AnyKey("status"))
            error = try container.decodeIfPresent(String.self, forKey: AnyKey("error"))
            delayMs = try container.decodeIfPresent(Int.self, forKey: AnyKey("delay_ms"))
            retryable = try container.decodeIfPresent(Bool.self, forKey: AnyKey("retryable"))
        }
    }

    private func decodeLog(_ event: LLMCallLogEvent) throws -> LogPayload {
        try JSONDecoder().decode(LogPayload.self, from: JSONEncoder().encode(event))
    }

    func testStructuredLogPayloadMatchesObservabilityContract() throws {
        let ok = try decodeLog(
            LLMCallLog.makeEvent(
                event: "llm_call_ok",
                label: "unit",
                attempt: 1,
                attempts: 1,
                durationMs: 4,
                timestamp: "2026-12-23T12:00:00.000Z"
            )
        )
        XCTAssertEqual(ok.msg, "llm_call_ok")
        XCTAssertEqual(
            ok.keys,
            [
                "agent_id", "attempt", "attempts", "duration_ms", "label", "msg", "scope_id", "tenant_id", "timestamp",
                "user_id",
            ]
        )
        XCTAssertEqual(ok.timestamp, "2026-12-23T12:00:00.000Z")
        XCTAssertEqual(ok.label, "unit")
        XCTAssertEqual(ok.attempt, 1)
        XCTAssertEqual(ok.attempts, 1)
        XCTAssertEqual(ok.durationMs, 4)
        XCTAssertNil(ok.kind)
        XCTAssertNil(ok.retryable)
        let failed = try decodeLog(
            LLMCallLog.makeEvent(
                event: "llm_call_failed",
                label: "unit",
                kind: .httpServer,
                attempt: 2,
                attempts: 2,
                durationMs: 9,
                status: 503,
                error: "HTTP 503",
                timestamp: "2026-12-23T12:00:00.000Z"
            )
        )
        XCTAssertEqual(failed.msg, "llm_call_failed")
        XCTAssertEqual(
            failed.keys,
            [
                "agent_id", "attempt", "attempts", "duration_ms", "error", "kind", "label",
                "msg", "retryable", "scope_id", "status", "tenant_id", "timestamp", "user_id",
            ]
        )
        XCTAssertEqual(failed.kind, "http_server")
        XCTAssertEqual(failed.retryable, true)
        XCTAssertEqual(failed.status, 503)
        XCTAssertEqual(failed.error, "HTTP 503")
        let retry = try decodeLog(
            LLMCallLog.makeEvent(
                event: "llm_call_retry",
                label: "unit",
                kind: .timeoutRead,
                attempt: 1,
                attempts: 2,
                durationMs: 5,
                error: "timeout",
                delayMs: 500,
                timestamp: "2026-12-23T12:00:00.000Z"
            )
        )
        XCTAssertEqual(retry.msg, "llm_call_retry")
        XCTAssertEqual(
            retry.keys,
            [
                "agent_id", "attempt", "attempts", "delay_ms", "duration_ms", "error", "kind",
                "label", "msg", "retryable", "scope_id", "tenant_id", "timestamp", "user_id",
            ]
        )
        XCTAssertEqual(retry.delayMs, 500)
        XCTAssertEqual(retry.retryable, true)
        XCTAssertEqual(retry.error, "timeout")
        XCTAssertEqual(retry.status, nil)
        XCTAssertTrue(LLMCallLog.timestamp(Date()).hasSuffix("Z"))
    }

    func testHTTPStatusClassification() {
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 400), .httpClient)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 401), .httpAuth)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 402), .httpQuota)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 403), .httpAuth)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 429), .httpRateLimit)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 500), .httpServer)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 503), .httpServer)
    }

    func testRetryableKindsMatrix() {
        let retryable: [LLMFailureKind] = [
            .timeoutRead, .timeoutConnect, .timeoutWrite, .timeoutPool,
            .connection, .protocolViolation, .httpRateLimit, .httpServer,
        ]
        for kind in retryable {
            XCTAssertTrue(kind.isRetryable, "\(kind.rawValue) should retry")
        }
        let permanent: [LLMFailureKind] = [
            .unconfigured, .cancelled, .httpAuth, .httpQuota, .httpClient,
            .invalidResponse, .empty, .invalidURL, .encodeFailed, .unknown,
        ]
        for kind in permanent {
            XCTAssertFalse(kind.isRetryable, "\(kind.rawValue) must not retry")
        }
    }

    func testRetryPolicyCapsAtTwoAttempts() {
        XCTAssertEqual(LLMRetryPolicy(maxAttempts: 9).maxAttempts, 2)
        XCTAssertEqual(LLMRetryPolicy(maxAttempts: 0).maxAttempts, 1)
        XCTAssertEqual(LLMRetryPolicy.singleAttempt.maxAttempts, 1)
        XCTAssertEqual(LLMRetryPolicy.background.maxAttempts, 2)
        XCTAssertEqual(LLMRetryPolicy(baseDelay: 0.5).delay(afterAttempt: 1), 0.5)
        XCTAssertEqual(LLMRetryPolicy(baseDelay: 0.5).delay(afterAttempt: 2), 1.0)
    }

    func testChatTransportTimeoutCoversBackgroundRetry() {
        XCTAssertEqual(
            MCPClient.chatTransportTimeout(for: 120, background: false),
            150,
            accuracy: 0.001
        )
        XCTAssertEqual(
            MCPClient.chatTransportTimeout(for: 120, background: true),
            270.5,
            accuracy: 0.001
        )
    }

    func testNormalizeURLErrors() {
        XCTAssertEqual(
            OpenAIError.normalize(URLError(.timedOut)).kind, .timeoutRead
        )
        XCTAssertEqual(
            OpenAIError.normalize(URLError(.cancelled)).kind, .cancelled
        )
        XCTAssertEqual(
            OpenAIError.normalize(URLError(.cannotConnectToHost)).kind, .connection
        )
        let http = OpenAIError.httpError(402, "")
        XCTAssertEqual(http.kind, .httpQuota)
        XCTAssertEqual(http.statusCode, 402)
        XCTAssertFalse(http.isRetryable)
    }

    func testAsyncBackgroundRetryRecoversAfterTimeout() async throws {
        let stub = StubURLProtocol.state
        stub.respond = { attempt in
            if attempt == 1 {
                return (nil, nil, URLError(.timedOut))
            }
            return (self.response(200), self.successBody, nil)
        }
        let result = try await client().chat(
            request: request(),
            baseURL: "https://example.invalid/v1",
            label: "unit_async",
            retryPolicy: LLMRetryPolicy(maxAttempts: 2, baseDelay: 0)
        )
        XCTAssertEqual(result.choices.first?.message.content, "ok")
        XCTAssertEqual(stub.requests, 2)
    }

    func testAsyncSingleAttemptDoesNotRetry() async {
        let stub = StubURLProtocol.state
        stub.respond = { _ in (nil, nil, URLError(.timedOut)) }
        do {
            _ = try await client().chat(
                request: request(),
                baseURL: "https://example.invalid/v1",
                label: "unit_async"
            )
            XCTFail("expected timeout")
        } catch let error as OpenAIError {
            XCTAssertEqual(error.kind, .timeoutRead)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(stub.requests, 1)
    }

    func testAsyncAuthFailureDoesNotRetryEvenWhenBackground() async {
        let stub = StubURLProtocol.state
        stub.respond = { _ in (self.response(401), Data("{\"error\":\"auth\"}".utf8), nil) }
        do {
            _ = try await client().chat(
                request: request(),
                baseURL: "https://example.invalid/v1",
                retryPolicy: .background
            )
            XCTFail("expected auth error")
        } catch let error as OpenAIError {
            XCTAssertEqual(error.kind, .httpAuth)
            XCTAssertEqual(error.statusCode, 401)
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(stub.requests, 1)
    }

    func testAsyncServerErrorRetriesOnceForBackground() async {
        let stub = StubURLProtocol.state
        stub.respond = { _ in (self.response(503), Data(), nil) }
        do {
            _ = try await client().chat(
                request: request(),
                baseURL: "https://example.invalid/v1",
                retryPolicy: LLMRetryPolicy(maxAttempts: 2, baseDelay: 0)
            )
            XCTFail("expected server error")
        } catch let error as OpenAIError {
            XCTAssertEqual(error.kind, .httpServer)
            XCTAssertEqual(error.statusCode, 503)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(stub.requests, 2)
    }

    func testCallbackBackgroundRetryRecovers() {
        let stub = StubURLProtocol.state
        stub.respond = { attempt in
            if attempt == 1 {
                return (nil, nil, URLError(.networkConnectionLost))
            }
            return (self.response(200), self.successBody, nil)
        }
        let expectation = expectation(description: "chat")
        var content: String?
        client().chat(
            request: request(),
            baseURL: "https://example.invalid/v1",
            label: "unit_callback",
            retryPolicy: LLMRetryPolicy(maxAttempts: 2, baseDelay: 0)
        ) { result in
            if case .success(let response) = result {
                content = response.choices.first?.message.content
            }
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
        XCTAssertEqual(content, "ok")
        XCTAssertEqual(stub.requests, 2)
    }
}
