import Foundation
import AppKit

/// Orchestrator for enhancement: builds the system+user messages, dispatches
/// to a concrete `EnhancementProvider`, and applies `OutputFilter` to the
/// result. Stateless from the caller's perspective; per-process state for
/// rate-limiting lives inside.
@MainActor
final class EnhancementService: ObservableObject {

    private var lastRequestAt: Date?
    private let log = Log.category("Enhancement")
    private let maxAttempts: Int
    private let retryInitialDelay: TimeInterval
    private let rateLimitInterval: TimeInterval

    @Published private(set) var lastSystemMessageSent: String = ""
    @Published private(set) var lastUserMessageSent: String = ""

    init(
        maxAttempts: Int = 3,
        retryInitialDelay: TimeInterval = 1.0,
        rateLimitInterval: TimeInterval = 1.0
    ) {
        self.maxAttempts = maxAttempts
        self.retryInitialDelay = retryInitialDelay
        self.rateLimitInterval = rateLimitInterval
    }

    /// Build the user message — VoiceInk-style `<TRANSCRIPT>` wrapping.
    nonisolated static func buildUserMessage(rawText: String) -> String {
        "\n<TRANSCRIPT>\n\(rawText)\n</TRANSCRIPT>"
    }

    /// Concatenate the prompt's system text with optional context blocks.
    nonisolated static func buildSystemMessage(
        prompt: CustomPrompt,
        selectedText: String?,
        clipboardText: String?,
        dictionaryRules: [MockDictRule]
    ) -> String {
        var parts: [String] = [prompt.systemText]

        if let s = selectedText, !s.isEmpty {
            parts.append("\n<CURRENTLY_SELECTED_TEXT>\n\(s)\n</CURRENTLY_SELECTED_TEXT>")
        }
        if let c = clipboardText, !c.isEmpty {
            parts.append("\n<CLIPBOARD_CONTEXT>\n\(c)\n</CLIPBOARD_CONTEXT>")
        }
        if !dictionaryRules.isEmpty {
            parts.append(buildVocabularyBlock(dictionaryRules))
        }
        return parts.joined()
    }

    nonisolated private static func buildVocabularyBlock(_ rules: [MockDictRule]) -> String {
        let limit = 100
        let kept = rules.prefix(limit)
        let truncated = rules.count > limit
        var lines = ["\n<CUSTOM_VOCABULARY>"]
        for rule in kept {
            lines.append("\(rule.trigger) -> \(rule.replacement)")
        }
        if truncated { lines.append("... (truncated)") }
        lines.append("</CUSTOM_VOCABULARY>")
        return lines.joined(separator: "\n")
    }

    /// Enhance `rawText` using the given prompt + provider. Retries on
    /// transient failures; runs `OutputFilter` on the result.
    /// Honors `Task.isCancelled` between attempts.
    func enhance(
        rawText: String,
        prompt: CustomPrompt,
        provider: EnhancementProvider,
        kind: EnhancementProviderKind,
        model: String,
        selectedText: String?,
        clipboardText: String?,
        dictionaryRules: [MockDictRule],
        retryOnTimeout: Bool = false
    ) async throws -> EnhancementResult {
        do {
            try await rateLimit()
            try Task.checkCancellation()
        } catch is CancellationError {
            throw EnhancementError.cancelled
        }

        let system = Self.buildSystemMessage(
            prompt: prompt,
            selectedText: selectedText,
            clipboardText: clipboardText,
            dictionaryRules: dictionaryRules
        )
        let user = Self.buildUserMessage(rawText: rawText)
        lastSystemMessageSent = system
        lastUserMessageSent = user

        let started = Date()
        var attempt = 0
        var delay = retryInitialDelay
        var lastError: Error = EnhancementError.providerError("no attempts ran")

        while attempt < maxAttempts {
            attempt += 1
            do {
                try Task.checkCancellation()
                let raw = try await provider.enhance(
                    systemMessage: system, userMessage: user, model: model)
                let filtered = OutputFilter.filter(raw)
                let elapsed = Date().timeIntervalSince(started)
                return EnhancementResult(
                    enhancedText: filtered,
                    provider: kind,
                    modelName: model,
                    promptName: prompt.title,
                    durationSec: elapsed
                )
            } catch let err as EnhancementError {
                lastError = err
                if !shouldRetry(err, retryOnTimeout: retryOnTimeout) || attempt >= maxAttempts {
                    throw err
                }
                log.info("enhancement attempt \(attempt) failed (\(err.localizedDescription, privacy: .public)); retrying in \(delay)s")
                do {
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                } catch is CancellationError {
                    throw EnhancementError.cancelled
                }
                delay *= 2
            } catch is CancellationError {
                throw EnhancementError.cancelled
            } catch {
                throw EnhancementError.providerError(error.localizedDescription)
            }
        }
        // Unreachable in practice (the loop always exits via return/throw),
        // but the compiler can't prove it.
        throw lastError
    }

    private func shouldRetry(_ err: EnhancementError, retryOnTimeout: Bool) -> Bool {
        switch err {
        case .serverError, .rateLimitExceeded, .networkError: return true
        case .timeout: return retryOnTimeout
        default: return false
        }
    }

    /// Single shared 1-req/sec throttle across all providers and shortcuts.
    private func rateLimit() async throws {
        if let last = lastRequestAt {
            let waited = Date().timeIntervalSince(last)
            if waited < rateLimitInterval {
                let remaining = rateLimitInterval - waited
                try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
        }
        lastRequestAt = Date()
    }
}
