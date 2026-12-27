import Foundation

/// AI translation client
public final class Translator {
    public static let shared = Translator()
    private init() {}

    // MARK: - System Prompt

    private func buildSystemPrompt(source: String, target: String) -> String {
        let config = ConfigManager.shared.config
        if target == "auto" {
            return PromptManager.shared.prompt(
                for: "translate_auto",
                variables: [
                    "first": config.translation.firstLang,
                    "second": config.translation.secondLang,
                ],
            )
        }
        return PromptManager.shared.prompt(
            for: "translate",
            variables: ["source": source, "target": target],
        )
    }

    private func makeRequest(text: String, source: String, target: String) -> OpenAIChatRequest {
        let config = ConfigManager.shared.config
        let content = PromptManager.composeUserPrompt(
            system: buildSystemPrompt(source: source, target: target),
            content: text,
        )
        return OpenAIChatRequest(
            model: config.ai.model,
            messages: [
                .init(role: "user", content: content)
            ],
            temperature: 0.1,
            thinking: .init(type: "enabled"),
            reasoningEffort: "low",
        )
    }

    /// Chat transport used by the retry policy; injectable so both paths share one implementation.
    typealias ChatCall = (
        OpenAIChatRequest, @escaping (Result<OpenAIChatResponse, Error>) -> Void
    ) -> Void

    /// Run one auto-target translation, retrying once in a fixed direction when the
    /// policy says the first answer is unusable. Used by both the callback and async paths.
    static func runWithRetry(
        input: String,
        target: String,
        firstLang: String,
        secondLang: String,
        firstRequest: OpenAIChatRequest,
        retryRequest: @escaping (String) -> OpenAIChatRequest,
        chat: @escaping ChatCall,
        completion: @escaping (String?, Error?) -> Void,
    ) {
        chat(firstRequest) { result in
            switch result {
            case .success(let response):
                let content = response.choices.first?.message.content ?? ""
                guard target == "auto",
                    TranslationRetryPolicy.shouldRetry(input: input, output: content)
                else {
                    completion(content, nil)
                    return
                }
                let fixed = TranslationRetryPolicy.fallbackTarget(
                    for: input, firstLang: firstLang, secondLang: secondLang,
                )
                debugLog("[Translator] auto result unchanged or empty, retrying target=\(fixed)")
                chat(retryRequest(fixed)) { retry in
                    switch retry {
                    case .success(let retried):
                        completion(retried.choices.first?.message.content ?? content, nil)
                    case .failure:
                        completion(content, nil)
                    }
                }
            case .failure(let error):
                completion(nil, error)
            }
        }
    }

    /// Internal translation calls go through the local proxy using the configured model name.
    private static func proxyTarget() throws -> (OpenAIClient, String) {
        let config = ConfigManager.shared.config
        guard
            !config.ai.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw TranslationError.missingModel
        }
        guard config.modelProxy?.enabled == true else {
            throw TranslationError.proxyDisabled
        }
        let client = OpenAIClient(
            headers: TokenProxyManager.shared.internalProxyHeaders)
        return (client, TokenProxyManager.shared.proxyBaseURL)
    }

    // MARK: - Callback

    @discardableResult
    public func translate(
        text: String, source: String = "auto", target: String = "zh",
        completion: @escaping (String?, Error?) -> Void,
    ) -> URLSessionTask? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion("", nil)
            return nil
        }
        let config = ConfigManager.shared.config
        let client: OpenAIClient
        let baseURL: String
        do {
            (client, baseURL) = try Self.proxyTarget()
        } catch {
            completion(nil, error)
            return nil
        }
        Self.runWithRetry(
            input: text,
            target: target,
            firstLang: config.translation.firstLang,
            secondLang: config.translation.secondLang,
            firstRequest: makeRequest(text: text, source: source, target: target),
            retryRequest: { self.makeRequest(text: text, source: "auto", target: $0) },
            chat: { request, done in
                client.chat(
                    request: request, baseURL: baseURL,
                    label: "translate", completion: done
                )
            },
            completion: completion,
        )
        return nil
    }

    // MARK: - Async

    public func translate(text: String, source: String = "auto", target: String = "zh") async throws
        -> String
    {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ""
        }
        let config = ConfigManager.shared.config
        let (client, baseURL) = try Self.proxyTarget()
        return try await withCheckedThrowingContinuation { continuation in
            Self.runWithRetry(
                input: text,
                target: target,
                firstLang: config.translation.firstLang,
                secondLang: config.translation.secondLang,
                firstRequest: makeRequest(text: text, source: source, target: target),
                retryRequest: { self.makeRequest(text: text, source: "auto", target: $0) },
                chat: { request, done in
                    client.chat(
                        request: request, baseURL: baseURL,
                        label: "translate", completion: done
                    )
                },
                completion: { content, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: content ?? "")
                    }
                },
            )
        }
    }
}

// MARK: - Errors

public enum TranslationError: Error, LocalizedError {
    case missingModel
    case proxyDisabled
    case apiError

    public var errorDescription: String? {
        switch self {
        case .missingModel: L10n.Error.missingModel
        case .proxyDisabled: L10n.Error.proxyDisabled
        case .apiError: L10n.Error.apiFailed
        }
    }
}
