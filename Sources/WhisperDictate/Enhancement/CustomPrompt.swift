import Foundation

/// User-editable prompt the LLM sees as its system message.
/// `isPredefined` + `isCustomized` together implement "ship better defaults
/// without losing user edits": predefined seeds get re-seeded from code on
/// every launch unless the user has touched them (`isCustomized == true`).
struct CustomPrompt: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    var title: String
    var systemText: String
    var icon: String              // SF Symbol name
    var isPredefined: Bool
    var isCustomized: Bool

    init(
        id: UUID = UUID(),
        title: String,
        systemText: String,
        icon: String,
        isPredefined: Bool = false,
        isCustomized: Bool = false
    ) {
        self.id = id
        self.title = title
        self.systemText = systemText
        self.icon = icon
        self.isPredefined = isPredefined
        self.isCustomized = isCustomized
    }
}

/// Stable UUIDs so re-seeding finds existing entries across launches.
enum PredefinedPromptIds {
    static let `default`  = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let email      = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let slack      = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    static let codeComment = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
    static let verbatim   = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
}

/// Verbatim copies of §3.3. Edit here to ship updated defaults to users.
enum SeededPrompts {
    static let all: [CustomPrompt] = [
        CustomPrompt(
            id: PredefinedPromptIds.default,
            title: "Default",
            systemText:
                "Clean up the transcript: fix capitalization, punctuation, and obvious speech errors. " +
                "Preserve the speaker's voice and meaning. Respond in the same language as the transcript. " +
                "Output only the cleaned text — no commentary, no preamble.",
            icon: "sparkles",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.email,
            title: "Email",
            systemText:
                "Rewrite the transcript as a polished email body. Correct grammar, structure with clear " +
                "paragraphs, and use a professional tone. Respond in the same language as the transcript. " +
                "Output only the email body — no salutation, no signature, no commentary, unless they appear " +
                "in the transcript.",
            icon: "envelope",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.slack,
            title: "Slack / Chat",
            systemText:
                "Rewrite the transcript as a casual chat message. Correct grammar but keep it brief and " +
                "conversational. Respond in the same language as the transcript. Output only the message " +
                "text — no commentary.",
            icon: "bubble.left",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.codeComment,
            title: "Code comment",
            systemText:
                "Rewrite the transcript as a concise code comment in imperative mood. Respond in English. " +
                "Output only the comment text without comment delimiters (no `//`, no `/* */`).",
            icon: "chevron.left.forwardslash.chevron.right",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.verbatim,
            title: "Verbatim",
            systemText:
                "Clean up the transcript with minimal changes. Fix only obvious word-level transcription " +
                "errors and add basic punctuation. Preserve all phrasing. Respond in the same language as " +
                "the transcript. Output only the cleaned text — no commentary.",
            icon: "text.alignleft",
            isPredefined: true
        ),
    ]
}
