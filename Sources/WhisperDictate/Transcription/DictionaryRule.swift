import Foundation

/// A custom-dictionary replacement applied to every transcript.
struct DictionaryRule: Identifiable, Hashable, Codable {
    var id = UUID()
    var trigger: String
    var replacement: String

    /// Seed dictionary applied on first launch (when no persisted rules exist).
    static let seedRules: [DictionaryRule] = [
        .init(trigger: "claude code",   replacement: "Claude Code"),
        .init(trigger: "i c e",         replacement: "ICE"),
        .init(trigger: "whisp",         replacement: "WhisperDictate"),
        .init(trigger: "kubectl",       replacement: "kubectl"),
        .init(trigger: "oh em w",       replacement: "OMW"),
        .init(trigger: "tee el dee r",  replacement: "TL;DR"),
        .init(trigger: "em dash",       replacement: "—"),
    ]
}
