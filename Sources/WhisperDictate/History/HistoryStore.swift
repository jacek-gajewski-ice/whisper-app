import Foundation
import SwiftUI

/// Group of records bucketed by day for the History panel.
/// Replaces the `MockData.HistoryGroup` shape — same fields, real data.
struct HistoryGroupReal: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let records: [HistoryRecord]
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var records: [HistoryRecord] = []

    private let log = Log.category("History")
    private let fileURL: URL

    init() {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.fileURL = support.appendingPathComponent("history.json")
        load()
    }

    func append(_ record: HistoryRecord) {
        records.insert(record, at: 0)
        save()
    }

    func delete(_ record: HistoryRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    /// Replaces the most recent record (records are stored newest-first).
    /// Used by `DictationController.reEnhanceLast` so re-running enhancement
    /// on the same transcript doesn't add a duplicate row.
    func replaceLast(_ record: HistoryRecord) {
        guard !records.isEmpty else { return }
        records[0] = record
        save()
    }

    func deleteAll() {
        records.removeAll()
        save()
    }

    /// Buckets records into "Today", "Yesterday", or a `MMM d` heading.
    func grouped(now: Date = Date(), calendar: Calendar = .current) -> [HistoryGroupReal] {
        let monthDay = DateFormatter()
        monthDay.dateFormat = "MMM d"

        var order: [String] = []
        var buckets: [String: [HistoryRecord]] = [:]
        for r in records {
            let name: String
            if calendar.isDateInToday(r.timestamp) {
                name = "Today"
            } else if calendar.isDateInYesterday(r.timestamp) {
                name = "Yesterday"
            } else {
                name = monthDay.string(from: r.timestamp)
            }
            if buckets[name] == nil {
                buckets[name] = []
                order.append(name)
            }
            buckets[name]?.append(r)
        }
        return order.map { HistoryGroupReal(name: $0, records: buckets[$0] ?? []) }
    }

    /// Search + chip filtering. Chip values match the HistoryPanel's hardcoded list.
    func filtered(query: String, chip: String, now: Date = Date(), calendar: Calendar = .current) -> [HistoryRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return records.filter { r in
            if !q.isEmpty, !r.displayText.lowercased().contains(q) { return false }
            switch chip {
            case "Today":
                return calendar.isDateInToday(r.timestamp)
            case "This week":
                return calendar.isDate(r.timestamp, equalTo: now, toGranularity: .weekOfYear)
            case "Polish":
                return r.language == "pl"
            case "English":
                return r.language == "en"
            default:
                return true   // "All" or unknown chip
            }
        }
    }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try Self.decoder.decode([HistoryRecord].self, from: data)
            records = decoded.sorted { $0.timestamp > $1.timestamp }
            log.info("loaded \(self.records.count) history records")
        } catch {
            log.error("history load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            let data = try Self.encoder.encode(records)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            log.error("history save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
