import Foundation

/// Type definitions surviving the Tier-2 migration: the Dictionary panel
/// still ships a default rule set as a seed, and the Models panel reuses
/// `ModelTag` to colour its row chips. The static history/stats/devices
/// arrays were deleted once the real backends took over.

enum ModelTag: String {
    case englishOnly, multilingual

    var label: String {
        switch self {
        case .englishOnly:  return "English-only"
        case .multilingual: return "Multilingual"
        }
    }
}

struct MockDictRule: Identifiable, Hashable, Codable {
    var id = UUID()
    var trigger: String
    var replacement: String
}

enum MockData {
    /// Seed dictionary applied on first launch (when no persisted rules exist).
    static let defaultDictionary: [MockDictRule] = [
        .init(trigger: "claude code",   replacement: "Claude Code"),
        .init(trigger: "i c e",         replacement: "ICE"),
        .init(trigger: "whisp",         replacement: "WhisperDictate"),
        .init(trigger: "kubectl",       replacement: "kubectl"),
        .init(trigger: "oh em w",       replacement: "OMW"),
        .init(trigger: "tee el dee r",  replacement: "TL;DR"),
        .init(trigger: "em dash",       replacement: "—"),
    ]
}
