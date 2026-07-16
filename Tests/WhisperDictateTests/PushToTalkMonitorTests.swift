import Testing
import Foundation
import AppKit
@testable import WhisperDictate

/// Push-to-talk monitor tests use the test seams (`_testFeedFlags`,
/// `_testMarkDirty`, `_testSetBinding`) to drive the state machine without
/// needing NSEvent construction or accessibility permissions. The hold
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

    private func makeMonitor(threshold: TimeInterval = 0.05) -> PushToTalkMonitor {
        let m = PushToTalkMonitor(holdThreshold: threshold)
        m._testSetBinding(Self.optionBinding())
        return m
    }

    @Test func long_hold_past_threshold_fires_only_long_hold() async throws {
        let monitor = makeMonitor(threshold: 0.05)
        var longCount = 0
        var tapCount = 0
        monitor.onLongHold = { longCount += 1 }
        monitor.onQuickTap = { tapCount += 1 }

        monitor._testFeedFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)  // 120 ms — past threshold
        monitor._testFeedFlags(rawFlags: Self.allUp)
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

        monitor._testFeedFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 10_000_000)  // 10 ms — under threshold
        monitor._testFeedFlags(rawFlags: Self.allUp)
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

        monitor._testFeedFlags(rawFlags: Self.optionDown)
        // Simulate a keyDown (e.g. ⌥-e for é) before the threshold.
        monitor._testMarkDirty()
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor._testFeedFlags(rawFlags: Self.allUp)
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

        monitor._testFeedFlags(rawFlags: Self.optionDown)
        monitor._testMarkDirty()
        // Release fast — under threshold.
        try await Task.sleep(nanoseconds: 10_000_000)
        monitor._testFeedFlags(rawFlags: Self.allUp)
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
        monitor._testFeedFlags(rawFlags: Self.optionDown)
        let optionPlusCommand = Self.optionDown | NSEvent.ModifierFlags.command.rawValue
        monitor._testFeedFlags(rawFlags: optionPlusCommand)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor._testFeedFlags(rawFlags: Self.allUp)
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
        monitor._testFeedFlags(rawFlags: Self.optionDown)
        monitor._testMarkDirty()
        try await Task.sleep(nanoseconds: 100_000_000)
        monitor._testFeedFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)

        // Second: a clean long-hold. Should fire onLongHold exactly once.
        monitor._testFeedFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        monitor._testFeedFlags(rawFlags: Self.allUp)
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
        monitor._testFeedFlags(rawFlags: Self.optionDown)
        try await Task.sleep(nanoseconds: 120_000_000)
        #expect(longCount == 1)
        monitor._testFeedFlags(rawFlags: Self.allUp)
        try await Task.sleep(nanoseconds: 30_000_000)
        // Release after a long-hold must not also fire a quick-tap.
        #expect(longCount == 1)
        #expect(tapCount == 0)
    }
}
