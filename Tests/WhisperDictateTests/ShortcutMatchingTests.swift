import Testing
import AppKit
@testable import WhisperDictate

@Suite struct ShortcutMatchingTests {
    private static let ctrlOpt = NSEvent.ModifierFlags([.control, .option]).rawValue
    private static let cmd = NSEvent.ModifierFlags.command.rawValue

    private static let defaults: [ShortcutKind: ShortcutBinding] = [
        .toggle: .toggleDefault,
        .repaste: .repasteDefault,
        .cancel: .cancelDefault,
        .reEnhance: ShortcutBinding(keyCode: 0x0F, modifierFlags: ctrlOpt, keyLabel: "R"),
    ]

    private func action(_ keyCode: UInt16, _ flags: UInt,
                        _ bindings: [ShortcutKind: ShortcutBinding] = defaults) -> ShortcutKind? {
        ShortcutManager.action(keyCode: keyCode, eventFlags: flags, bindings: bindings)
    }

    @Test func each_kind_matches_its_own_combo() {
        #expect(action(0x02, Self.ctrlOpt) == .toggle)
        #expect(action(0x09, Self.ctrlOpt) == .repaste)
        #expect(action(0x35, 0) == .cancel)
        #expect(action(0x0F, Self.ctrlOpt) == .reEnhance)
    }

    @Test func unrelated_key_returns_nil() {
        #expect(action(0x03, Self.ctrlOpt) == nil)
        #expect(action(0x02, 0) == nil)
    }

    @Test func extra_or_missing_modifiers_do_not_match() {
        #expect(action(0x02, Self.ctrlOpt | Self.cmd) == nil)
        #expect(action(0x02, NSEvent.ModifierFlags.control.rawValue) == nil)
        #expect(action(0x35, Self.cmd) == nil)
    }

    @Test func bare_modifier_binding_never_matches() {
        let bare = ShortcutBinding(keyCode: ShortcutBinding.bareModifierKeyCode,
                                   modifierFlags: NSEvent.ModifierFlags.option.rawValue,
                                   keyLabel: nil)
        let opt = NSEvent.ModifierFlags.option.rawValue
        #expect(action(ShortcutBinding.bareModifierKeyCode, opt, [.toggle: bare]) == nil)
    }

    /// Unbound is keyCode 0 with no flags; a bare A key press has the same shape.
    @Test func unbound_binding_never_matches() {
        #expect(action(0, 0, [.reEnhance: .reEnhanceDefault]) == nil)
    }

    @Test func priority_is_toggle_then_repaste_then_cancel_then_reenhance() {
        let combo = ShortcutBinding.toggleDefault
        #expect(action(0x02, Self.ctrlOpt,
                       [.toggle: combo, .repaste: combo, .cancel: combo, .reEnhance: combo]) == .toggle)
        #expect(action(0x02, Self.ctrlOpt,
                       [.repaste: combo, .cancel: combo, .reEnhance: combo]) == .repaste)
        #expect(action(0x02, Self.ctrlOpt, [.cancel: combo, .reEnhance: combo]) == .cancel)
        #expect(action(0x02, Self.ctrlOpt, [.reEnhance: combo]) == .reEnhance)
    }
}
