import Testing
import Foundation
@testable import WhisperDictate

@Suite struct StatsServiceDailyBucketsTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return c
    }()

    /// 2026-03-15 10:00 in the calendar's time zone.
    private static let now = date(2026, 3, 15, 10, 0)

    private static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private static func record(_ timestamp: Date, words: Int, durationSec: Double) -> HistoryRecord {
        HistoryRecord(timestamp: timestamp, text: "x", words: words, durationSec: durationSec,
                      modelName: "base", language: "en")
    }

    /// Window of 4 days is Mar 12 … Mar 15. Mar 14 is empty, Mar 1 is outside it.
    /// Mar 15 has two records: 30 words in 60 s (30 wpm) and 60 words in 30 s (120 wpm);
    /// the day is 90 words in 1.5 min = 60 wpm, not the 75 wpm mean of the two.
    private static let records: [HistoryRecord] = [
        record(date(2026, 3, 15, 9, 0), words: 30, durationSec: 60),
        record(date(2026, 3, 15, 0, 5), words: 60, durationSec: 30),
        record(date(2026, 3, 13, 23, 55), words: 10, durationSec: 0),
        record(date(2026, 3, 12, 8, 0), words: 20, durationSec: 120),
        record(date(2026, 3, 1, 12, 0), words: 500, durationSec: 60),
    ]

    private static func buckets(_ metric: StatsService.DailyMetric, days: Int = 4) -> [Double] {
        StatsService.dailyBuckets(records: records, metric: metric, days: days, now: now, calendar: calendar)
    }

    @Test func sessions_count_records_per_day_oldest_first() {
        #expect(Self.buckets(.sessions) == [1, 1, 0, 2])
    }

    @Test func words_sum_per_day() {
        #expect(Self.buckets(.words) == [20, 10, 0, 90])
    }

    @Test func words_is_the_default_metric() {
        let series = StatsService.dailyBuckets(records: Self.records, days: 4, now: Self.now, calendar: Self.calendar)
        #expect(series == [20, 10, 0, 90])
    }

    @Test func keystrokes_are_five_per_word() {
        #expect(Self.buckets(.keystrokes) == [100, 50, 0, 450])
    }

    @Test func wpm_is_the_days_words_over_its_minutes() {
        // Mar 13 has words but no duration, Mar 14 has nothing: both 0.
        #expect(Self.buckets(.wpm) == [10, 0, 0, 60])
    }

    @Test func days_sets_the_window_length() {
        #expect(Self.buckets(.sessions, days: 2) == [0, 2])
        #expect(StatsService.dailyBuckets(records: Self.records, now: Self.now, calendar: Self.calendar).count == 12)
        #expect(Self.buckets(.sessions, days: 0) == [])
    }

    @Test func a_wider_window_reaches_older_records() {
        // 15 days: Mar 1 … Mar 15, so the Mar 1 record lands in the first bucket.
        let series = Self.buckets(.words, days: 15)
        #expect(series.first == 500)
        #expect(series.last == 90)
    }
}
