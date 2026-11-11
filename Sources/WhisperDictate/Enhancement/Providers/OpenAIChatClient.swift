import Foundation

struct OpenAIChatClient: EnhancementProvider {
    let apiKey: String
    let baseURL: URL
    let extraHeaders: [String: String]
    let session: URLSession
    let timeoutSeconds: Int

    static func openAI(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) -> OpenAIChatClient {
        OpenAIChatClient(
            apiKey: apiKey,
            baseURL: URL(string: "https://api.openai.com/v1")!,
            extraHeaders: [:],
            session: session,
            timeoutSeconds: timeoutSeconds
        )
    }

    static func openRouter(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) -> OpenAIChatClient {
        OpenAIChatClient(
            apiKey: apiKey,
            baseURL: URL(string: "https://openrouter.ai/api/v1")!,
            extraHeaders: [
                "HTTP-Referer": "https://github.com/jacek-gajewski-ice/whisper-app",
                "X-Title":      "WhisperDictate",
            ],
            session: session,
            timeoutSeconds: timeoutSeconds
        )
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard !apiKey.isEmpty else {
            throw EnhancementError.notConfigured("API key missing")
        }
        var req = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        req.timeoutInterval = TimeInterval(timeoutSeconds)

        let lowered = model.lowercased()
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemMessage],
                ["role": "user",   "content": userMessage],
            ],
        ]
        // GPT-6 at its default reasoning effort rejects sampling parameters.
        if !lowered.hasPrefix("gpt-6") {
            body["temperature"] = lowered.hasPrefix("gpt-5") ? 1.0 : 0.3
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw EnhancementError.invalidResponse("missing choices[0].message.content")
        }
        return content
    }

    func verify() async -> (isValid: Bool, message: String?) {
        do {
            _ = try await enhance(
                systemMessage: "ping", userMessage: "ping",
                model: (baseURL.host == "api.openai.com" ? EnhancementProviderKind.openAI : .openRouter).defaultModel
            )
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
