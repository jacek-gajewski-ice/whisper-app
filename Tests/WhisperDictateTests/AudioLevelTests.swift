import Testing
import Foundation
@testable import WhisperDictate

@MainActor
@Suite struct AudioLevelTests {

    @Test func starts_at_zero() {
        #expect(AudioLevel().value == 0)
    }

    @Test func update_moves_30_percent_towards_the_raw_sample() {
        let level = AudioLevel()
        level.update(raw: 1)
        #expect(abs(level.value - 0.3) < 0.0001)
        level.update(raw: 1)
        #expect(abs(level.value - 0.51) < 0.0001)
    }

    @Test func reset_returns_to_zero() {
        let level = AudioLevel()
        level.update(raw: 1)
        level.reset()
        #expect(level.value == 0)
    }
}
