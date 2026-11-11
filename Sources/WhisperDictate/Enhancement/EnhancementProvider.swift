import Foundation

enum EnhancementProviderKind: String, Codable, CaseIterable, Identifiable {
    case anthropic
    case openAI
    case openRouter
    case ollama
    case claudeCodeCLI

    var id: String { rawValue }

    var requiresAPIKey: Bool {
        switch self {
        case .ollama, .claudeCodeCLI: return false
        default: return true
        }
    }

    var displayName: String {
        switch self {
        case .anthropic:     return "Anthropic"
        case .openAI:        return "OpenAI"
        case .openRouter:    return "OpenRouter"
        case .ollama:        return "Ollama"
        case .claudeCodeCLI: return "Claude Code CLI"
        }
    }

    var defaultModel: String {
        switch self {
        case .anthropic:     return "claude-haiku-4-5"
        case .openAI:        return "gpt-6-luna"
        case .openRouter:    return "openai/gpt-oss-120b"
        case .ollama:        return ""           // user picks from local install
        case .claudeCodeCLI: return ""           // n/a — CLI picks its own model
        }
    }

    /// Hardcoded model lists for v1. Ollama populates dynamically; OpenRouter
    /// is free-text; CLI ignores.
    var hardcodedModels: [String] {
        switch self {
        case .anthropic:  return ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-haiku-4-5"]
        case .openAI:     return ["gpt-6-astra", "gpt-6.1-sol", "gpt-6.1-terra", "gpt-6-luna"]
        default:          return []
        }
    }

    /// The offered models, plus `current` when it is a stored id no longer offered, so the picker never shows blank.
    func modelChoices(including current: String) -> [String] {
        current.isEmpty || hardcodedModels.contains(current) ? hardcodedModels : hardcodedModels + [current]
    }

    /// 15s for cloud, 60s for local. Spec §10.
    var defaultTimeoutSeconds: Int {
        switch self {
        case .ollama, .claudeCodeCLI: return 60
        default: return 15
        }
    }
}

struct EnhancementResult: Equatable {
    let enhancedText: String
    let provider: EnhancementProviderKind
    let modelName: String
    let promptName: String
    let durationSec: Double
}

enum EnhancementError: LocalizedError, Equatable {
    case notConfigured(String)
    case invalidResponse(String)
    case rateLimitExceeded
    case serverError(Int, String)
    case clientError(Int, String)
    case timeout
    case networkError(String)
    case cancelled
    case providerError(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let m):  return "Provider not configured: \(m)"
        case .invalidResponse(let m): return "Invalid response from provider: \(m)"
        case .rateLimitExceeded:     return "Rate limit exceeded — try again in a moment."
        case .serverError(let s, let m):  return "Provider server error (\(s)): \(m)"
        case .clientError(let s, let m):  return "Provider client error (\(s)): \(m)"
        case .timeout:               return "Provider request timed out."
        case .networkError(let m):   return "Network error: \(m)"
        case .cancelled:             return "Enhancement cancelled."
        case .providerError(let m):  return m
        }
    }
}

protocol EnhancementProvider {
    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String
    /// Cheap probe used by "Verify" / "Test connection" buttons.
    /// `isValid == true` ⇒ provider is reachable and authenticated.
    func verify() async -> (isValid: Bool, message: String?)
}

extension EnhancementProviderKind {
    /// Builds a client from the saved settings. A non-nil `apiKey` is used as given
    /// instead of the Keychain; a missing or empty key yields nil for the cloud kinds.
    func makeProvider(apiKey: String? = nil) -> EnhancementProvider? {
        let timeout = Defaults.enhancementTimeout(for: self)
        func resolvedKey() -> String? {
            guard let key = apiKey ?? KeychainStore.loadAPIKey(for: self), !key.isEmpty else { return nil }
            return key
        }
        switch self {
        case .anthropic:
            guard let key = resolvedKey() else { return nil }
            return AnthropicClient(apiKey: key, timeoutSeconds: timeout)
        case .openAI:
            guard let key = resolvedKey() else { return nil }
            return OpenAIChatClient.openAI(apiKey: key, timeoutSeconds: timeout)
        case .openRouter:
            guard let key = resolvedKey() else { return nil }
            return OpenAIChatClient.openRouter(apiKey: key, timeoutSeconds: timeout)
        case .ollama:
            guard let url = URL(string: Defaults.enhancementOllamaBaseURL) else { return nil }
            return OllamaClient(baseURL: url, timeoutSeconds: timeout)
        case .claudeCodeCLI:
            return ClaudeCodeCLIClient(args: Defaults.enhancementClaudeCodeCLIArgs, timeoutSeconds: timeout)
        }
    }
}
