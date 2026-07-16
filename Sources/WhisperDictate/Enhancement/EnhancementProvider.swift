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
        case .openAI:        return "gpt-5-mini"
        case .openRouter:    return "openai/gpt-oss-120b"
        case .ollama:        return ""           // user picks from local install
        case .claudeCodeCLI: return ""           // n/a — CLI picks its own model
        }
    }

    /// Hardcoded model lists for v1. Ollama populates dynamically; OpenRouter
    /// is free-text; CLI ignores.
    var hardcodedModels: [String] {
        switch self {
        case .anthropic:  return ["claude-opus-4-7", "claude-sonnet-4-6", "claude-haiku-4-5"]
        case .openAI:     return ["gpt-5", "gpt-5-mini", "gpt-5-nano", "gpt-4.1", "gpt-4.1-mini"]
        default:          return []
        }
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
