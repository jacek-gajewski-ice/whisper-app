import Testing
import AppKit
@testable import WhisperDictate

@Suite struct FloatingHUDCancelHintTests {
    @Test func default_cancel_binding_reads_esc_to_cancel() {
        #expect(FloatingHUD.cancelHint(for: ShortcutKind.cancel.defaultBinding) == "Esc to cancel")
    }

    @Test func rebound_combo_shows_modifiers_then_key() {
        let binding = ShortcutBinding(keyCode: 0x0D, // kVK_ANSI_W
                                      modifierFlags: NSEvent.ModifierFlags([.control, .option]).rawValue,
                                      keyLabel: "W")
        #expect(FloatingHUD.cancelHint(for: binding) == "⌃⌥W to cancel")
    }

    @Test func unbound_binding_has_no_hint() {
        #expect(FloatingHUD.cancelHint(for: ShortcutBinding(keyCode: 0, modifierFlags: 0, keyLabel: nil)) == nil)
    }

    /// A bare modifier never fires as a key-down shortcut, so no hint promises it.
    @Test func bare_modifier_binding_has_no_hint() {
        let bare = ShortcutBinding(keyCode: ShortcutBinding.bareModifierKeyCode,
                                   modifierFlags: NSEvent.ModifierFlags.option.rawValue,
                                   keyLabel: nil)
        #expect(FloatingHUD.cancelHint(for: bare) == nil)
    }
}
