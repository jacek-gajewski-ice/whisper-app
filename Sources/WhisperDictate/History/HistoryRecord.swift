import Foundation

/// A single completed transcription. Persisted to JSON-on-disk by `HistoryStore`.
/// Kept Codable + value-typed so the on-disk format is human-readable.
struct HistoryRecord: Identifiable, Hashable, Codable {
    let id: UUID
    let timestamp: Date
    let text: String
    let words: Int
    let durationSec: TimeInterval
    let modelName: String
    let language: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        text: String,
        words: Int,
        durationSec: TimeInterval,
        modelName: String,
        language: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.words = words
        self.durationSec = durationSec
        self.modelName = modelName
        self.language = language
    }
}

extension HistoryRecord {
    /// "14:32" — 24h HH:mm. Matches the HistoryRow formatting used by the panel.
    var hhmm: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: timestamp)
    }

    /// "0:11" — m:ss with floored seconds. Display-only.
    var mmss: String {
        let total = max(0, Int(durationSec.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
