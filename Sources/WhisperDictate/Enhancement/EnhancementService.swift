import Foundation
import AppKit

/// Orchestrator for enhancement: builds the system+user messages, dispatches
/// to a concrete `EnhancementProvider`, and applies `OutputFilter` to the
/// result. Stateless from the caller's perspective; per-process state for
/// rate-limiting lives inside.
@MainActor
final class EnhancementService: ObservableObject {

    // Dispatch state added in Task 14.
    private var lastRequestAt: Date?
    private let log = Log.category("Enhancement")

    /// Last system+user pair sent, exposed for the Enhancement panel's
    /// "debug" disclosure (see §11.1).
    @Published private(set) var lastSystemMessageSent: String = ""
    @Published private(set) var lastUserMessageSent: String = ""

    nonisolated static func buildUserMessage(rawText: String) -> String {
        "\n<TRANSCRIPT>\n\(rawText)\n</TRANSCRIPT>"
    }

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
}
