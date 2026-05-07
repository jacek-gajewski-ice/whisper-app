import Foundation

/// Post-processes raw LLM output before it reaches the paste path:
///
/// 1. Strips reasoning-model artefacts (`<thinking>`, `<think>`,
///    `<reasoning>`) — verbatim port of VoiceInk's
///    `AIEnhancementOutputFilter`.
/// 2. Maps the `EMPTY` sentinel to "" — used by seeded prompts to signal
///    "the transcript was silence or filler; paste nothing".
///    `DictationController.handleResult` already short-circuits on empty
///    text, so the user just sees no paste.
/// 3. Strips matched outer quotes the LLM sometimes wraps the whole
///    output in (the user's `<TRANSCRIPT>` envelope tempts models to
///    echo a quoted reply). Conservative: only ASCII single/double
///    quotes, only when first and last char of the trimmed output match.
enum OutputFilter {
    static func filter(_ text: String) -> String {
        var out = text
        for pattern in reasoningPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            out = regex.stringByReplacingMatches(
                in: out,
                options: [],
                range: NSRange(out.startIndex..., in: out),
                withTemplate: ""
            )
        }
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out == "EMPTY" { return "" }
        out = stripOuterQuotes(out)
        return out
    }

    private static let reasoningPatterns = [
        #"(?s)<thinking>(.*?)</thinking>"#,
        #"(?s)<think>(.*?)</think>"#,
        #"(?s)<reasoning>(.*?)</reasoning>"#,
    ]

    private static func stripOuterQuotes(_ text: String) -> String {
        guard let first = text.first, let last = text.last,
              text.count >= 2, first == last,
              first == "\"" || first == "'" else {
            return text
        }
        return String(text.dropFirst().dropLast())
    }
}
