import Testing
import Foundation
@testable import WhisperDictate

/// Trigger-routing tests for `DictationController.handlePttTrigger`. We can
/// only safely exercise the no-op branches without real audio capture; the
/// "from .recording" branches can't be unit-tested because driving the
/// controller into `.recording` requires the AVFoundation recorder to start
/// (mic permission + a real device).
@MainActor
@Suite(.serialized) struct DictationControllerTriggerTests {

    @Test func quick_tap_from_idle_is_a_no_op() {
        let controller = DictationController()
        if case .idle = controller.state {
            // expected starting state
        } else {
            Issue.record("controller did not start idle: \(controller.state.description)")
        }
        controller.handlePttTrigger(.quickTap)
        if case .idle = controller.state {
            // still idle — quick tap from idle must never auto-start.
        } else {
            Issue.record("quickTap from idle changed state to \(controller.state.description)")
        }
        #expect(controller.lastTranscript == "")
    }

    @Test func audio_level_starts_at_zero() {
        let controller = DictationController()
        #expect(controller.audioLevel.value == 0)
    }

    @Test func cancel_from_idle_is_a_no_op() {
        let controller = DictationController()
        controller.cancel()
        if case .idle = controller.state {
            // expected
        } else {
            Issue.record("cancel from idle changed state to \(controller.state.description)")
        }
    }

    @Test func re_paste_when_empty_is_a_no_op() {
        let controller = DictationController()
        controller.repasteLast()
        // Just verifying no crash and state unchanged.
        if case .idle = controller.state {
            // expected
        } else {
            Issue.record("repasteLast from idle changed state to \(controller.state.description)")
        }
    }

    // Enhancement must be ready without any view having appeared (menu-bar agent, dashboard closed at launch).
    @Test func fresh_controller_has_an_active_prompt() {
        let controller = DictationController()
        #expect(controller.promptStore.activePrompt != nil)
    }

    // Only a recording the long-hold started may be discarded; from idle there is nothing to undo.
    @Test func chord_after_hold_from_idle_is_a_no_op() {
        let controller = DictationController()
        controller.handlePttChordAfterHold()
        #expect(controller.state == .idle)
    }

    // captureOnKeyDown is off by default, so press began/aborted must not touch state.
    @Test func press_began_and_aborted_with_setting_off_are_no_ops() {
        let controller = DictationController()
        controller.handlePttPressBegan()
        controller.handlePttPressAborted()
        #expect(controller.state == .idle)
        #expect(controller.recordingStart == nil)
    }
}
