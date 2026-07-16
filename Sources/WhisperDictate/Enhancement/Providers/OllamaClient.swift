import Foundation

struct OllamaClient: EnhancementProvider {
    let baseURL: URL
    let session: URLSession
    let timeoutSeconds: Int

    init(baseURL: URL, session: URLSession = .shared, timeoutSeconds: Int = 60) {
        self.baseURL = baseURL
        self.session = session
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard !model.isEmpty else { throw EnhancementError.notConfigured("Ollama model not selected") }
        var req = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        // num_ctx: Ollama's default is 2048, which silently truncates our
        // seeded prompts (the Default prompt with few-shot examples + the
        // language directive + a longer transcript can run ~1.5k–2.5k
        // tokens). Truncation makes small models fall back to "just add
        // punctuation" instead of applying the cleanup rules. 8192 leaves
        // generous headroom for any prompt + transcript we'd realistically
        // produce. num_predict: -1 = no output cap (Ollama default for chat
        // is unlimited but be explicit).
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemMessage],
                ["role": "user",   "content": userMessage],
            ],
            "stream": false,
            "options": [
                "temperature": 0.3,
                "num_ctx": 8192,
                "num_predict": -1,
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw EnhancementError.invalidResponse("missing message.content")
        }
        return content
    }

    func listModels() async throws -> [String] {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        req.httpMethod = "GET"
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            throw EnhancementError.invalidResponse("malformed /api/tags response")
        }
        return models.compactMap { $0["name"] as? String }
    }

    func verify() async -> (isValid: Bool, message: String?) {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/version"))
        req.httpMethod = "GET"
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        do {
            let (_, response) = try await ProviderHTTP.send(req, session: session)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return (false, "Ollama not running")
            }
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
