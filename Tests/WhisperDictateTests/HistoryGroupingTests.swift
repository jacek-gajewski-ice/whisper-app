import Testing
import Foundation
@testable import WhisperDictate

@Suite struct HistoryGroupingTests {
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

    private static func record(_ timestamp: Date, _ text: String = "x") -> HistoryRecord {
        HistoryRecord(timestamp: timestamp, text: text, words: 1, durationSec: 1,
                      modelName: "base", language: "en")
    }

    private static func group(_ records: [HistoryRecord]) -> [HistoryGroupReal] {
        HistoryStore.grouped(records, now: now, calendar: calendar)
    }

    @Test func empty_input_gives_no_groups() {
        #expect(Self.group([]).isEmpty)
    }

    @Test func record_earlier_on_the_same_day_is_today() {
        let r = Self.record(Self.date(2026, 3, 15, 0, 1))
        #expect(Self.group([r]) == [HistoryGroupReal(name: "Today", records: [r])])
    }

    @Test func record_at_23_59_the_previous_day_is_yesterday() {
        let r = Self.record(Self.date(2026, 3, 14, 23, 59))
        #expect(Self.group([r]) == [HistoryGroupReal(name: "Yesterday", records: [r])])
    }

    /// The heading is locale-dependent, so it is compared against a formatter
    /// in the default locale pinned to the test calendar's time zone.
    @Test func older_records_are_headed_by_their_calendar_day() {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        f.timeZone = Self.calendar.timeZone
        let march10 = f.string(from: Self.date(2026, 3, 10, 12, 0))
        let march9 = f.string(from: Self.date(2026, 3, 9, 12, 0))

        let late10 = Self.record(Self.date(2026, 3, 10, 23, 30))
        let early10 = Self.record(Self.date(2026, 3, 10, 0, 30))
        let on9 = Self.record(Self.date(2026, 3, 9, 8, 0))

        #expect(march10 != march9)
        #expect(Self.group([late10, early10, on9]) == [
            HistoryGroupReal(name: march10, records: [late10, early10]),
            HistoryGroupReal(name: march9, records: [on9]),
        ])
    }

    @Test func groups_follow_first_appearance_and_records_keep_input_order() {
        let y1 = Self.record(Self.date(2026, 3, 14, 9, 0), "y1")
        let t1 = Self.record(Self.date(2026, 3, 15, 8, 0), "t1")
        let y2 = Self.record(Self.date(2026, 3, 14, 18, 0), "y2")
        let t2 = Self.record(Self.date(2026, 3, 15, 7, 0), "t2")

        #expect(Self.group([y1, t1, y2, t2]) == [
            HistoryGroupReal(name: "Yesterday", records: [y1, y2]),
            HistoryGroupReal(name: "Today", records: [t1, t2]),
        ])
    }

    @Test func same_month_and_day_in_different_years_are_separate_groups_named_with_their_year() {
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        f.timeZone = Self.calendar.timeZone
        let thisYear = Self.record(Self.date(2026, 1, 5, 12, 0))
        let lastYear = Self.record(Self.date(2025, 1, 5, 12, 0))
        let groups = Self.group([thisYear, lastYear])

        #expect(groups.count == 2)
        #expect(groups.first?.records == [thisYear])
        #expect(groups.first?.name.contains("2026") == false)
        #expect(groups.last == HistoryGroupReal(name: f.string(from: Self.date(2025, 1, 5, 12, 0)), records: [lastYear]))
    }

    @Test func zero_retention_keeps_everything() {
        let old = Self.record(Self.date(2000, 1, 1, 0, 0))
        #expect(HistoryStore.pruned([old], retentionDays: 0, now: Self.now) == [old])
    }

    @Test func retention_drops_records_older_than_the_limit() {
        let inside = Self.record(Self.now.addingTimeInterval(-30 * 86_400 + 1))
        let edge = Self.record(Self.now.addingTimeInterval(-30 * 86_400))
        let outside = Self.record(Self.now.addingTimeInterval(-30 * 86_400 - 1))
        #expect(HistoryStore.pruned([inside, edge, outside], retentionDays: 30, now: Self.now) == [inside, edge])
    }
}
