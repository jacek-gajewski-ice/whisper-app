import Foundation
import SwiftUI

/// Group of records bucketed by day for the History panel.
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
    // Serial, so snapshots reach the file in the order they were taken.
    private let writeQueue = DispatchQueue(label: "com.gajewskij.WhisperDictate.history-write")

    nonisolated static let defaultFileURL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WhisperDictate", isDirectory: true)
        .appendingPathComponent("history.json")

    init(fileURL: URL = HistoryStore.defaultFileURL) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        self.fileURL = fileURL
        load()
    }

    func append(_ record: HistoryRecord) {
        records.insert(record, at: 0)
        records = Self.pruned(records, retentionDays: Defaults.historyRetentionDays)
        save()
    }

    func clearAll() {
        records = []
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

    /// Records newer than `retentionDays` days before `now`; 0 keeps everything.
    nonisolated static func pruned(_ records: [HistoryRecord], retentionDays: Int, now: Date = Date()) -> [HistoryRecord] {
        guard retentionDays > 0 else { return records }
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        return records.filter { $0.timestamp >= cutoff }
    }

    /// Buckets records by calendar day, headed "Today", "Yesterday", `MMM d`,
    /// or `MMM d, yyyy` for days outside the year of `now`.
    nonisolated static func grouped(_ records: [HistoryRecord], now: Date = Date(), calendar: Calendar = .current) -> [HistoryGroupReal] {
        func formatter(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.dateFormat = format
            // Heading must name the same day the calendar bucketed the record into.
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            return f
        }
        let monthDay = formatter("MMM d")
        let monthDayYear = formatter("MMM d, yyyy")

        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        let thisYear = calendar.component(.year, from: now)

        var order: [Date] = []
        var buckets: [Date: [HistoryRecord]] = [:]
        for r in records {
            let day = calendar.startOfDay(for: r.timestamp)
            if buckets[day] == nil {
                buckets[day] = []
                order.append(day)
            }
            buckets[day]?.append(r)
        }
        return order.map { day in
            let name: String
            if calendar.isDate(day, inSameDayAs: now) {
                name = "Today"
            } else if calendar.isDate(day, inSameDayAs: yesterday) {
                name = "Yesterday"
            } else if calendar.component(.year, from: day) == thisYear {
                name = monthDay.string(from: day)
            } else {
                name = monthDayYear.string(from: day)
            }
            return HistoryGroupReal(name: name, records: buckets[day] ?? [])
        }
    }

    /// The `limit` most frequent language codes in `records`, ties broken by code so chips keep their order.
    nonisolated static func topLanguages(_ records: [HistoryRecord], limit: Int = 3) -> [String] {
        let counts = Dictionary(records.map { ($0.language, 1) }, uniquingKeysWith: +)
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map(\.key)
    }

    /// Search + chip filtering. A chip is "All", "Today", "This week" or a language code.
    func filtered(query: String, chip: String, now: Date = Date(), calendar: Calendar = .current) -> [HistoryRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return records.filter { r in
            if !q.isEmpty, !r.displayText.lowercased().contains(q) { return false }
            switch chip {
            case "All":
                return true
            case "Today":
                return calendar.isDate(r.timestamp, inSameDayAs: now)
            case "This week":
                return calendar.isDate(r.timestamp, equalTo: now, toGranularity: .weekOfYear)
            default:
                return r.language == chip
            }
        }
    }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try Self.decoder.decode([HistoryRecord].self, from: data)
            let sorted = decoded.sorted { $0.timestamp > $1.timestamp }
            records = Self.pruned(sorted, retentionDays: Defaults.historyRetentionDays)
            log.info("loaded \(self.records.count) history records")
            if records.count != sorted.count { save() }
        } catch {
            log.error("history load failed: \(error.localizedDescription, privacy: .public)")
            moveUnreadableFileAside()
        }
    }

    /// Keeps a file that failed to load out of the way of the next save.
    private func moveUnreadableFileAside() {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let base = fileURL.deletingPathExtension().lastPathComponent
        let aside = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(base).unreadable-\(stamp.string(from: Date())).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: aside)
            log.error("moved unreadable history to \(aside.path, privacy: .public)")
        } catch {
            log.error("could not move unreadable history aside: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        let snapshot = records
        let url = fileURL
        let log = self.log
        writeQueue.async {
            do {
                let e = JSONEncoder()
                e.dateEncodingStrategy = .iso8601
                e.outputFormatting = [.prettyPrinted, .sortedKeys]
                try e.encode(snapshot).write(to: url, options: [.atomic])
            } catch {
                log.error("history save failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Blocks until every write queued so far has finished. Used at quit and by tests.
    func waitForPendingWrites() {
        writeQueue.sync {}
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
