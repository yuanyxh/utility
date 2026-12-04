import Foundation

/// AI translation client
public final class Translator {
    public static let shared = Translator()
    private init() {}

    // MARK: - System Prompt

    private func buildSystemPrompt(source: String, target: String) -> String {
        let config = ConfigManager.shared.config
        if !config.translation.prompt.isEmpty {
            var prompt = config.translation.prompt
                .replacingOccurrences(of: "{source}", with: source)
            if target == "auto" {
                prompt = prompt.replacingOccurrences(of: "{target}", with: "auto")
            } else {
                prompt = prompt.replacingOccurrences(of: "{target}", with: target)
            }
            return prompt
        }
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
        return OpenAIChatRequest(
            model: config.ai.model,
            messages: [
                .init(role: "system", content: buildSystemPrompt(source: source, target: target)),
                .init(role: "user", content: text),
            ],
            temperature: 0.1,
            thinking: .init(type: "enabled"),
            reasoningEffort: "low",
        )
    }

    // MARK: - Callback

    @discardableResult
    public func translate(
        text: String, source: String = "auto", target: String = "zh",
        completion: @escaping (String?, Error?) -> Void,
    ) -> URLSessionTask? {
        let config = ConfigManager.shared.config
        guard !config.ai.apiKey.isEmpty else {
            completion(nil, TranslationError.missingAPIKey)
            return nil
        }

        let client = OpenAIClient(apiKey: config.ai.apiKey)
        client.chat(
            request: makeRequest(text: text, source: source, target: target),
            baseURL: config.ai.baseURL,
        ) { result in
            switch result {
            case .success(let response):
                let content = response.choices.first?.message.content ?? ""
                guard target == "auto",
                    TranslationRetryPolicy.shouldRetry(input: text, output: content)
                else {
                    completion(content, nil)
                    return
                }
                let fixed = TranslationRetryPolicy.fallbackTarget(
                    for: text,
                    firstLang: config.translation.firstLang,
                    secondLang: config.translation.secondLang,
                )
                debugLog("[Translator] auto result unchanged or empty, retrying target=\(fixed)")
                client.chat(
                    request: self.makeRequest(text: text, source: "auto", target: fixed),
                    baseURL: config.ai.baseURL,
                ) { retry in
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
        return nil
    }

    // MARK: - Async

    public func translate(text: String, source: String = "auto", target: String = "zh") async throws
        -> String
    {
        let config = ConfigManager.shared.config
        guard !config.ai.apiKey.isEmpty else {
            throw TranslationError.missingAPIKey
        }

        let client = OpenAIClient(apiKey: config.ai.apiKey)
        let response = try await client.chat(
            request: makeRequest(text: text, source: source, target: target),
            baseURL: config.ai.baseURL,
        )
        let content = response.choices.first?.message.content ?? ""
        guard target == "auto",
            TranslationRetryPolicy.shouldRetry(input: text, output: content)
        else {
            return content
        }
        let fixed = TranslationRetryPolicy.fallbackTarget(
            for: text,
            firstLang: config.translation.firstLang,
            secondLang: config.translation.secondLang,
        )
        debugLog("[Translator] auto result unchanged or empty, retrying target=\(fixed)")
        do {
            let retried = try await client.chat(
                request: makeRequest(text: text, source: "auto", target: fixed),
                baseURL: config.ai.baseURL,
            )
            return retried.choices.first?.message.content ?? content
        } catch {
            debugLog("[Translator] retry failed: \(error.localizedDescription)")
            return content
        }
    }
}

// MARK: - Errors

public enum TranslationError: Error, LocalizedError {
    case missingAPIKey
    case apiError

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: L10n.Error.missingApiKey
        case .apiError: L10n.Error.apiFailed
        }
    }
}
