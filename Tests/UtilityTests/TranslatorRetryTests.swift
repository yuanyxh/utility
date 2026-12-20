import XCTest

@testable import utility

final class TranslatorRetryTests: XCTestCase {
    private func request(_ content: String) -> OpenAIChatRequest {
        OpenAIChatRequest(model: "test", messages: [.init(role: "user", content: content)])
    }

    private func response(_ content: String) -> OpenAIChatResponse {
        OpenAIChatResponse(
            id: nil,
            model: nil,
            choices: [
                .init(
                    index: 0,
                    message: .init(role: "assistant", content: content, reasoningContent: nil),
                    finishReason: "stop"
                )
            ],
        )
    }

    func testEmptyOutputRetriesOnceInFixedDirection() {
        var retriedTargets: [String] = []
        var output: String?
        Translator.runWithRetry(
            input: "你好",
            target: "auto",
            firstLang: "zh",
            secondLang: "en",
            firstRequest: request("auto"),
            retryRequest: { fixed in
                retriedTargets.append(fixed)
                return self.request(fixed)
            },
            chat: { req, done in
                let target = req.messages.first?.content
                done(.success(self.response(target == "en" ? "hello" : "")))
            },
            completion: { content, _ in output = content },
        )
        XCTAssertEqual(retriedTargets, ["en"])
        XCTAssertEqual(output, "hello")
    }

    func testRetryFailureKeepsFirstOutput() {
        var calls = 0
        var output: String?
        Translator.runWithRetry(
            input: "你好",
            target: "auto",
            firstLang: "zh",
            secondLang: "en",
            firstRequest: request("auto"),
            retryRequest: { self.request($0) },
            chat: { _, done in
                calls += 1
                if calls == 1 {
                    done(.success(self.response("你好")))
                } else {
                    done(.failure(NSError(domain: "test", code: 1)))
                }
            },
            completion: { content, _ in output = content },
        )
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(output, "你好")
    }

    func testFixedTargetDoesNotRetry() {
        var calls = 0
        var output: String?
        Translator.runWithRetry(
            input: "你好",
            target: "en",
            firstLang: "zh",
            secondLang: "en",
            firstRequest: request("en"),
            retryRequest: { self.request($0) },
            chat: { _, done in
                calls += 1
                done(.success(self.response("")))
            },
            completion: { content, _ in output = content },
        )
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(output, "")
    }

    func testFirstCallFailurePropagatesWithoutRetry() {
        var calls = 0
        var received: Error?
        Translator.runWithRetry(
            input: "你好",
            target: "auto",
            firstLang: "zh",
            secondLang: "en",
            firstRequest: request("auto"),
            retryRequest: { self.request($0) },
            chat: { _, done in
                calls += 1
                done(.failure(NSError(domain: "test", code: 2)))
            },
            completion: { _, error in received = error },
        )
        XCTAssertEqual(calls, 1)
        XCTAssertNotNil(received)
    }

    func testEmptyInputSkipsRequest() async throws {
        var callbackOutput: String?
        var callbackError: Error?
        let task = Translator.shared.translate(text: "  \n") { output, error in
            callbackOutput = output
            callbackError = error
        }
        XCTAssertNil(task)
        XCTAssertEqual(callbackOutput, "")
        XCTAssertNil(callbackError)

        let output = try await Translator.shared.translate(text: " \n")
        XCTAssertEqual(output, "")
    }
}
