import Foundation

/// Aggregated stats for the Dashboard tiles + hero. Pure functions over a
/// `HistoryRecord` array, so they're trivially testable and zero-allocation
/// for re-renders that share the same input.
struct WeeklyStats {
    var sessions: Int
    var words: Int
    var wpm: Double
    var keystrokesSaved: Int

    var deltaSessions: Int
    var deltaWords: Int
    var deltaWPM: Double
    var deltaKeystrokes: Int

    /// "4m 12s" — for the hero copy. Based on the assumption that one dictated
    /// word saves ~0.4s of typing (≈150 wpm reasonably-typed).
    var timeSavedDisplay: String {
        let seconds = Int(Double(words) * 0.4)
        let m = seconds / 60
        let s = seconds % 60
        return "\(m)m \(String(format: "%02d", s))s"
    }
}

enum StatsService {
    /// Average word length in characters; defines "keystrokes saved per word".
    private static let avgWordLength = 5

    static func weekly(records: [HistoryRecord], now: Date = Date(), calendar: Calendar = .current) -> WeeklyStats {
        let thisWeek = records.filter { calendar.isDate($0.timestamp, equalTo: now, toGranularity: .weekOfYear) }
        let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: now) ?? now
        let lastWeek = records.filter { calendar.isDate($0.timestamp, equalTo: lastWeekStart, toGranularity: .weekOfYear) }

        let curr = aggregate(thisWeek)
        let prev = aggregate(lastWeek)

        return WeeklyStats(
            sessions: curr.sessions,
            words: curr.words,
            wpm: curr.wpm,
            keystrokesSaved: curr.keystrokes,
            deltaSessions: curr.sessions - prev.sessions,
            deltaWords: curr.words - prev.words,
            deltaWPM: curr.wpm - prev.wpm,
            deltaKeystrokes: curr.keystrokes - prev.keystrokes
        )
    }

    enum DailyMetric { case sessions, words, wpm, keystrokes }

    /// Per-day values of `metric` across the most recent `days` buckets, oldest → newest.
    /// Used as the sparkline input. Returns zeros for empty days.
    static func dailyBuckets(records: [HistoryRecord], metric: DailyMetric = .words, days: Int = 12, now: Date = Date(), calendar: Calendar = .current) -> [Double] {
        guard days > 0 else { return [] }
        let endDay = calendar.startOfDay(for: now)
        var perDay = Array(repeating: [HistoryRecord](), count: days)
        for r in records {
            let day = calendar.startOfDay(for: r.timestamp)
            guard let diff = calendar.dateComponents([.day], from: day, to: endDay).day else { continue }
            let idx = days - 1 - diff
            if idx >= 0 && idx < days { perDay[idx].append(r) }
        }
        // Same aggregate as the weekly figures, so WPM stays a ratio of totals per day.
        return perDay.map { dayRecords in
            let a = aggregate(dayRecords)
            switch metric {
            case .sessions: return Double(a.sessions)
            case .words: return Double(a.words)
            case .wpm: return a.wpm
            case .keystrokes: return Double(a.keystrokes)
            }
        }
    }

    // MARK: - Internals

    private struct Aggregate {
        let sessions: Int
        let words: Int
        let wpm: Double
        let keystrokes: Int
    }

    private static func aggregate(_ records: [HistoryRecord]) -> Aggregate {
        let sessions = records.count
        let words = records.reduce(0) { $0 + $1.words }
        let totalSec = records.reduce(0.0) { $0 + $1.durationSec }
        let wpm = totalSec > 0 ? Double(words) / (totalSec / 60.0) : 0
        let keystrokes = words * avgWordLength
        return Aggregate(sessions: sessions, words: words, wpm: wpm, keystrokes: keystrokes)
    }
}
