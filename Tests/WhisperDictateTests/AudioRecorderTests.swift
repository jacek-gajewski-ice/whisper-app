import Testing
import Foundation
@testable import WhisperDictate

@Suite struct AudioRecorderTests {

    @Test func current_power_is_zero_when_not_recording() {
        let recorder = AudioRecorder()
        #expect(recorder.currentPower() == 0)
    }

    @Test func normalize_power_clamps_silence_floor() {
        // -160 dB is AVFoundation's "silence" sentinel — must clamp to 0.
        #expect(AudioRecorder.normalizePower(db: -160) == 0)
        #expect(AudioRecorder.normalizePower(db: -100) == 0)
        #expect(AudioRecorder.normalizePower(db: -50) == 0)
    }

    @Test func normalize_power_maps_zero_db_to_one() {
        #expect(AudioRecorder.normalizePower(db: 0) == 1)
    }

    @Test func normalize_power_maps_midrange_linearly() {
        // -25 dB lies halfway through the -50…0 window.
        let v = AudioRecorder.normalizePower(db: -25)
        #expect(abs(v - 0.5) < 0.0001)
    }

    @Test func normalize_power_clamps_above_zero() {
        #expect(AudioRecorder.normalizePower(db: 5) == 1)
    }
}

@Suite struct CoreAudioInputSwitcherTests {
    @Test func uid_round_trips_for_current_default_input() throws {
        // Read-only; skipped on a machine with no input device.
        guard let id = CoreAudioInputSwitcher.currentDefaultInput else { return }
        let uid = try #require(CoreAudioInputSwitcher.uid(forDevice: id))
        #expect(CoreAudioInputSwitcher.deviceID(forUID: uid) == id)
    }
}
