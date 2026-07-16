import Foundation

/// A single completed transcription. Persisted to JSON-on-disk by `HistoryStore`.
/// Kept Codable + value-typed so the on-disk format is human-readable.
///
/// Enhancement fields are all optional and additive — older saved records
/// without them decode fine.
struct HistoryRecord: Identifiable, Hashable, Codable {
    let id: UUID
    let timestamp: Date
    let text: String                        // raw transcript (post-dictionary, pre-enhancement)
    let words: Int
    let durationSec: TimeInterval
    let modelName: String
    let language: String

    var enhancedText: String?
    var promptName: String?
    var provider: String?                   // displayName of EnhancementProviderKind
    var enhancementModel: String?
    var enhancementDurationSec: Double?

    init(
        id: UUID = UUID(),
        timestamp: Date,
        text: String,
        words: Int,
        durationSec: TimeInterval,
        modelName: String,
        language: String,
        enhancedText: String? = nil,
        promptName: String? = nil,
        provider: String? = nil,
        enhancementModel: String? = nil,
        enhancementDurationSec: Double? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.words = words
        self.durationSec = durationSec
        self.modelName = modelName
        self.language = language
        self.enhancedText = enhancedText
        self.promptName = promptName
        self.provider = provider
        self.enhancementModel = enhancementModel
        self.enhancementDurationSec = enhancementDurationSec
    }
}

extension HistoryRecord {
    /// Prefers the enhanced output, falls back to raw. UI uses this.
    var displayText: String { enhancedText ?? text }

    var hhmm: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: timestamp)
    }

    var mmss: String {
        let total = max(0, Int(durationSec.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
