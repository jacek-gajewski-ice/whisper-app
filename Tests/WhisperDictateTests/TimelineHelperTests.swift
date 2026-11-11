import Testing
import Foundation
@testable import WhisperDictate

@Suite struct TimelineHelperTests {

    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func format(_ seconds: TimeInterval) -> String {
        TimelineHelper.format(elapsedSince: start, now: start.addingTimeInterval(seconds))
    }

    @Test func zero_seconds() {
        #expect(format(0) == "00:00")
    }

    @Test func fifty_nine_seconds() {
        #expect(format(59) == "00:59")
    }

    @Test func one_minute() {
        #expect(format(60) == "01:00")
    }

    @Test func sixty_one_seconds() {
        #expect(format(61) == "01:01")
    }

    @Test func over_an_hour_keeps_counting_minutes() {
        #expect(format(3661) == "61:01")
    }

    @Test func partial_seconds_round_down() {
        #expect(format(59.9) == "00:59")
    }

    @Test func negative_elapsed_clamps_to_zero() {
        #expect(format(-5) == "00:00")
    }
}
