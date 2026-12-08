import Testing
import Foundation
import AppKit
@testable import WhisperDictate

/// Push-to-talk monitor tests drive the production flags handler
/// (`handleFlags(rawFlags:)`) plus the `_testMarkDirty` / `_testSetBinding`
/// seams, without needing NSEvent construction or accessibility permissions. The hold
/// threshold is shrunk to 50ms so timer-based assertions stay fast.
@Suite(.serialized) struct PushToTalkMonitorTests {

    /// Bare-⌥ binding — matches the production default.
    private static func optionBinding() -> ShortcutBinding {
        ShortcutBinding(
            keyCode: ShortcutBinding.bareModifierKeyCode,
            modifierFlags: NSEvent.ModifierFlags.option.rawValue,
            keyLabel: nil
        )
    }

    private static let optionDown: UInt = NSEvent.ModifierFlags.option.rawValue
    private static let allUp: UInt = 0

    private func makeMonitor(threshold: TimeInterval = 0.05, chordGrace: TimeInterval = 0.1) -> PushToTalkMonitor {
        let m = PushToTalkMonitor(holdThreshold: threshold, chordGrace: chordGrace)
        m._testSetBinding(Self.optionBinding())
        return m
    }

    @Test func long_hold_past_threshold_fires_only_long_hold() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)  // 120 ms — past threshold
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(longCount == 1)
        #expect(tapCount == 0)
    }

    @Test func quick_release_fires_only_quick_tap() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 10_000_000)  // 10 ms — under threshold
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 100_000_000)

        #expect(tapCount == 1)
        #expect(longCount == 0)
    }

    @Test func intervening_keydown_during_long_hold_suppresses_both() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        // Simulate a keyDown (e.g. ⌥-e for é) before the threshold.
        monitor._testMarkDirty()
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(longCount == 0)
        #expect(tapCount == 0)
    }

    @Test func intervening_keydown_during_quick_window_suppresses_tap() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        monitor._testMarkDirty()
        // Release fast — under threshold.
        try await Task.sleep(nanoseconds: 10_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(longCount == 0)
        #expect(tapCount == 0)
    }

    @Test func extra_modifier_added_during_hold_suppresses_both() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        // Press ⌥, then add ⌘ while still holding ⌥.
        monitor.handleFlags(rawFlags: Self.optionDown)
        let optionPlusCommand = Self.optionDown | NSEvent.ModifierFlags.command.rawValue
        monitor.handleFlags(rawFlags: optionPlusCommand)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(longCount == 0)
        #expect(tapCount == 0)
    }

    @Test func sequential_gestures_do_not_bleed_state() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        // First: a chord (dirty). Should produce nothing.
        monitor.handleFlags(rawFlags: Self.optionDown)
        monitor._testMarkDirty()
        try await Task.sleep(nanoseconds: 100_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        // Second: a clean long-hold. Should fire onLongHold exactly once.
        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(longCount == 1)
        #expect(tapCount == 0)
    }

    @Test func long_hold_release_is_a_no_op_after_fire() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        // Hold past threshold so onLongHold fires, then release.
        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        #expect(longCount == 1)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)
        // Release after a long-hold must not also fire a quick-tap.
        #expect(longCount == 1)
        #expect(tapCount == 0)
    }

    /// Feeds a short tap and a long hold; returns (longCount, tapCount).
    private func tapThenHold(_ monitor: PushToTalkMonitor) async throws -> (Int, Int) {
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 10_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)
        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)
        return (longCount, tapCount)
    }

    @Test func paused_monitor_ignores_flags() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        // The shortcut recorder pauses PTT through this notification.
        NotificationCenter.default.post(name: .shortcutsRecordingChanged, object: nil,
                                        userInfo: ["active": true])
        defer {
            NotificationCenter.default.post(name: .shortcutsRecordingChanged, object: nil,
                                            userInfo: ["active": false])
        }
        try await Task.sleep(nanoseconds: 20_000_000)

        let (longCount, tapCount) = try await tapThenHold(monitor)
        #expect(longCount == 0)
        #expect(tapCount == 0)
    }

    @Test func key_combo_binding_ignores_flags() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        // ⌥A is a key combo, not a bare modifier, so flags alone never trigger it.
        monitor._testSetBinding(ShortcutBinding(
            keyCode: 0,
            modifierFlags: NSEvent.ModifierFlags.option.rawValue,
            keyLabel: "A"
        ))

        let (longCount, tapCount) = try await tapThenHold(monitor)
        #expect(longCount == 0)
        #expect(tapCount == 0)
    }

    @Test func bare_binding_without_modifier_ignores_flags() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        monitor._testSetBinding(ShortcutBinding(
            keyCode: ShortcutBinding.bareModifierKeyCode,
            modifierFlags: 0,
            keyLabel: nil
        ))
        var longCount = 0
        monitor.onLongHold = { longCount += 1 }

        // All modifiers up "matches" an empty binding; it must not start a press.
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 120_000_000)

        #expect(longCount == 0)
    }

    @Test func chord_within_grace_after_long_hold_fires_once() async throws {
        let monitor = makeMonitor(threshold: 0.05, chordGrace: 0.2)
        var chordCount = 0
        var abortCount = 0
        monitor.onChordAfterHold = { chordCount += 1 }
        monitor.onPressAborted = { abortCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 100_000_000)  // long-hold fired 50 ms ago
        monitor._testMarkDirty()
        monitor._testMarkDirty()
        monitor.handleFlags(rawFlags: Self.optionDown | NSEvent.ModifierFlags.command.rawValue)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(chordCount == 1)
        #expect(abortCount == 0)
    }

    @Test func chord_after_grace_window_does_nothing() async throws {
        let monitor = makeMonitor(threshold: 0.05, chordGrace: 0.05)
        var chordCount = 0
        monitor.onChordAfterHold = { chordCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 200_000_000)  // long-hold fired 150 ms ago
        monitor._testMarkDirty()
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(chordCount == 0)
    }

    @Test func chord_before_long_hold_aborts_instead_of_chord_after_hold() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var events: [String] = []
        monitor.onPressBegan = { events.append("began") }
        monitor.onPressAborted = { events.append("aborted") }
        monitor.onChordAfterHold = { events.append("chord") }

        monitor.handleFlags(rawFlags: Self.optionDown)
        monitor._testMarkDirty()
        monitor._testMarkDirty()
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(events == ["began", "aborted"])
    }

    @Test func quick_tap_delivers_began_then_aborted_then_tap() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var events: [String] = []
        monitor.onPressBegan = { events.append("began") }
        monitor.onPressAborted = { events.append("aborted") }
        monitor.onQuickTap = { events.append("tap") }
        monitor.onLongHold = { events.append("hold") }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 10_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 100_000_000)

        #expect(events == ["began", "aborted", "tap"])
    }

    @Test func long_hold_delivers_began_then_hold_and_no_abort() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var events: [String] = []
        monitor.onPressBegan = { events.append("began") }
        monitor.onPressAborted = { events.append("aborted") }
        monitor.onLongHold = { events.append("hold") }

        monitor.handleFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(events == ["began", "hold"])
    }

    @Test func pausing_mid_press_delivers_aborted_once() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var abortCount = 0
        monitor.onPressAborted = { abortCount += 1 }

        monitor.handleFlags(rawFlags: Self.optionDown)
        NotificationCenter.default.post(name: .shortcutsRecordingChanged, object: nil,
                                        userInfo: ["active": true])
        defer {
            NotificationCenter.default.post(name: .shortcutsRecordingChanged, object: nil,
                                            userInfo: ["active": false])
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor.handleFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(abortCount == 1)
    }

    @Test func momentum_scroll_is_not_a_chord() {
        #expect(PushToTalkMonitor.isChordEvent(type: .scrollWheel, momentumPhase: []))
        #expect(!PushToTalkMonitor.isChordEvent(type: .scrollWheel, momentumPhase: .changed))
        #expect(PushToTalkMonitor.isChordEvent(type: .leftMouseDown, momentumPhase: []))
        #expect(PushToTalkMonitor.isChordEvent(type: .keyDown, momentumPhase: []))
    }
}
