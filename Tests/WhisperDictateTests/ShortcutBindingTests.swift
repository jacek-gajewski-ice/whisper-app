import Testing
import AppKit
@testable import WhisperDictate

@Suite struct ShortcutBindingTests {
    private static let ctrlOpt = NSEvent.ModifierFlags([.control, .option]).rawValue

    @Test func default_re_enhance_binding_is_unbound() {
        #expect(ShortcutBinding.reEnhanceDefault.isUnbound)
    }

    /// Key code 0 is the A key, so a combo on A must not read as "no shortcut".
    @Test func combo_on_the_a_key_is_not_unbound() {
        let binding = ShortcutBinding(keyCode: 0, modifierFlags: Self.ctrlOpt, keyLabel: "A")
        #expect(!binding.isUnbound)
        #expect(binding.matches(eventFlags: Self.ctrlOpt))
    }

    @Test func bare_a_key_is_not_unbound() {
        #expect(!ShortcutBinding(keyCode: 0, modifierFlags: 0, keyLabel: "A").isUnbound)
    }
}
