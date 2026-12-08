import Foundation

struct AnthropicClient: EnhancementProvider {
    let apiKey: String
    let session: URLSession
    let timeoutSeconds: Int

    init(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) {
        self.apiKey = apiKey
        self.session = session
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        try await enhance(systemMessage: systemMessage, userMessage: userMessage,
                          model: model, maxTokens: 4096)
    }

    func verify() async -> (isValid: Bool, message: String?) {
        do {
            _ = try await enhance(systemMessage: "ping", userMessage: "ping",
                                  model: EnhancementProviderKind.anthropic.defaultModel,
                                  maxTokens: 1, acceptTruncated: true)
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // Internal implementation that accepts an explicit token budget.
    // The protocol-satisfying overload above defaults to 4096;
    // verify() passes 1 to keep the probe cheap, so it must accept a truncated reply.
    func enhance(systemMessage: String, userMessage: String,
                 model: String, maxTokens: Int, acceptTruncated: Bool = false) async throws -> String {
        guard !apiKey.isEmpty else {
            throw EnhancementError.notConfigured("Anthropic API key missing")
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.timeoutInterval = TimeInterval(timeoutSeconds)

        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": systemMessage,
            "messages": [
                ["role": "user", "content": userMessage]
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw EnhancementError.invalidResponse("malformed JSON")
        }
        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.isEmpty else {
            throw EnhancementError.invalidResponse("no text blocks in response")
        }
        if !acceptTruncated, json["stop_reason"] as? String == "max_tokens" {
            throw EnhancementError.invalidResponse("output was truncated at the \(maxTokens)-token limit")
        }
        return text
    }
}

/// Shared HTTP helpers used by AnthropicClient, OpenAIChatClient, OllamaClient.
enum ProviderHTTP {
    static func send(_ req: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: req)
        } catch let urlError as URLError {
            switch urlError.code {
            case .cancelled: throw EnhancementError.cancelled
            case .timedOut:  throw EnhancementError.timeout
            case .appTransportSecurityRequiresSecureConnection:
                throw EnhancementError.notConfigured(
                    "ATS blocked the request — check Info.plist or endpoint URL")
            default:
                throw EnhancementError.networkError(urlError.localizedDescription)
            }
        }
    }

    static func mapStatus(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw EnhancementError.invalidResponse("non-HTTP response")
        }
        let body = String(data: data, encoding: .utf8) ?? ""
        switch http.statusCode {
        case 200..<300: return
        case 429:       throw EnhancementError.rateLimitExceeded
        case 400..<500: throw EnhancementError.clientError(http.statusCode, body)
        case 500..<600: throw EnhancementError.serverError(http.statusCode, body)
        default:        throw EnhancementError.invalidResponse("unexpected status \(http.statusCode)")
        }
    }
}
