import Foundation
import AppKit

/// A configurable global shortcut. `keyCode == bareModifierKeyCode` means the
/// trigger is a modifier alone (used by push-to-talk). For combo bindings the
/// `keyLabel` is captured at recording time so display stays consistent
/// without maintaining a full keyCode → string table.
///
/// `modifierFlags` stores both the device-independent modifier bits (⌃⌥⇧⌘)
/// AND the device-specific left/right side bits, so a binding can distinguish
/// left ⌥ from right ⌥. Legacy bindings written without side bits are treated
/// as "any side" by `matches(eventFlags:)`.
struct ShortcutBinding: Codable, Equatable {
    static let bareModifierKeyCode: UInt16 = 0xFFFF

    // Device-independent modifier bits (NSEvent.ModifierFlags raw values).
    static let bitShift:   UInt = 0x20000
    static let bitControl: UInt = 0x40000
    static let bitOption:  UInt = 0x80000
    static let bitCommand: UInt = 0x100000
    static let modBits: UInt = bitShift | bitControl | bitOption | bitCommand

    // Device-specific side bits (IOKit NX_DEVICE*_KEYMASK).
    static let bitLCtrl:   UInt = 0x0001
    static let bitLShift:  UInt = 0x0002
    static let bitRShift:  UInt = 0x0004
    static let bitLCmd:    UInt = 0x0008
    static let bitRCmd:    UInt = 0x0010
    static let bitLOption: UInt = 0x0020
    static let bitROption: UInt = 0x0040
    static let bitRCtrl:   UInt = 0x2000
    static let sideBits: UInt = bitLCtrl | bitLShift | bitRShift | bitLCmd | bitRCmd | bitLOption | bitROption | bitRCtrl
    static let relevantBits: UInt = modBits | sideBits

    var keyCode: UInt16
    var modifierFlags: UInt
    var keyLabel: String?

    var isBareModifier: Bool { keyCode == Self.bareModifierKeyCode }

    var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlags)
            .intersection(.deviceIndependentFlagsMask)
    }

    var displayKeys: [String] {
        var keys: [String] = []
        let raw = modifierFlags
        if raw & Self.bitControl != 0 {
            keys.append(decorate("⌃", left: raw & Self.bitLCtrl != 0,
                                       right: raw & Self.bitRCtrl != 0))
        }
        if raw & Self.bitOption != 0 {
            keys.append(decorate("⌥", left: raw & Self.bitLOption != 0,
                                       right: raw & Self.bitROption != 0))
        }
        if raw & Self.bitShift != 0 {
            keys.append(decorate("⇧", left: raw & Self.bitLShift != 0,
                                       right: raw & Self.bitRShift != 0))
        }
        if raw & Self.bitCommand != 0 {
            keys.append(decorate("⌘", left: raw & Self.bitLCmd != 0,
                                       right: raw & Self.bitRCmd != 0))
        }
        if let label = keyLabel { keys.append(label) }
        return keys
    }

    private func decorate(_ symbol: String, left: Bool, right: Bool) -> String {
        if left && !right { return "\(symbol)ᴸ" }
        if right && !left { return "\(symbol)ᴿ" }
        return symbol
    }

    /// Match the binding against a raw NSEvent `modifierFlags` value. The
    /// device-independent bits must match exactly; recorded side bits (if any)
    /// must be present in the event. A binding with no side bits is treated as
    /// "either side" so previously-saved bindings keep working.
    func matches(eventFlags: UInt) -> Bool {
        let eventMods = eventFlags & Self.modBits
        let bindingMods = modifierFlags & Self.modBits
        guard eventMods == bindingMods else { return false }
        let bindingSides = modifierFlags & Self.sideBits
        guard bindingSides != 0 else { return true }
        let eventSides = eventFlags & Self.sideBits
        return (eventSides & bindingSides) == bindingSides
    }

    static let pushToTalkDefault = ShortcutBinding(
        keyCode: bareModifierKeyCode,
        modifierFlags: NSEvent.ModifierFlags.option.rawValue,
        keyLabel: nil)

    static let toggleDefault = ShortcutBinding(
        keyCode: 0x02, // kVK_ANSI_D
        modifierFlags: NSEvent.ModifierFlags([.control, .option]).rawValue,
        keyLabel: "D")

    static let repasteDefault = ShortcutBinding(
        keyCode: 0x09, // kVK_ANSI_V
        modifierFlags: NSEvent.ModifierFlags([.control, .option]).rawValue,
        keyLabel: "V")

    static let cancelDefault = ShortcutBinding(
        keyCode: 0x35, // kVK_Escape
        modifierFlags: 0,
        keyLabel: "Esc")

    /// Default unbound — keyCode 0 with no modifiers means "no shortcut",
    /// rendered as "—" by `displayKeys`.
    static let reEnhanceDefault = ShortcutBinding(
        keyCode: 0,
        modifierFlags: 0,
        keyLabel: nil)
}

enum ShortcutKind: String, CaseIterable, Identifiable {
    case pushToTalk
    case toggle
    case repaste
    case cancel
    case reEnhance

    var id: String { rawValue }

    var defaultsKey: String {
        switch self {
        case .pushToTalk: return Defaults.pushToTalkBindingKey
        case .toggle:     return Defaults.toggleBindingKey
        case .repaste:    return Defaults.repasteBindingKey
        case .cancel:     return Defaults.cancelBindingKey
        case .reEnhance:  return Defaults.reEnhanceBindingKey
        }
    }

    var defaultBinding: ShortcutBinding {
        switch self {
        case .pushToTalk: return .pushToTalkDefault
        case .toggle:     return .toggleDefault
        case .repaste:    return .repasteDefault
        case .cancel:     return .cancelDefault
        case .reEnhance:  return .reEnhanceDefault
        }
    }

    /// Push-to-talk fires on a held modifier; the others are key-down combos.
    var allowsBareModifier: Bool { self == .pushToTalk }

    /// Cancel can be a bare key (Esc); the others must include a modifier
    /// so they don't collide with normal typing.
    var requiresModifier: Bool {
        switch self {
        case .pushToTalk, .cancel: return false
        case .toggle, .repaste, .reEnhance: return true
        }
    }
}

extension Notification.Name {
    /// Posted after any binding is persisted; monitors reload on this.
    static let shortcutBindingsChanged = Notification.Name("WhisperDictate.shortcutBindingsChanged")

    /// Posted when the recorder UI starts/stops listening. Monitors pause
    /// while active so the user can re-bind their own combos without
    /// triggering them.
    static let shortcutsRecordingChanged = Notification.Name("WhisperDictate.shortcutsRecordingChanged")
}

@MainActor
final class ShortcutBindings: ObservableObject {
    @Published private(set) var pushToTalk: ShortcutBinding
    @Published private(set) var toggle: ShortcutBinding
    @Published private(set) var repaste: ShortcutBinding
    @Published private(set) var cancel: ShortcutBinding
    @Published private(set) var reEnhance: ShortcutBinding
    @Published private(set) var recording: ShortcutKind?

    init() {
        pushToTalk = Defaults.binding(for: .pushToTalk)
        toggle     = Defaults.binding(for: .toggle)
        repaste    = Defaults.binding(for: .repaste)
        cancel     = Defaults.binding(for: .cancel)
        reEnhance  = Defaults.binding(for: .reEnhance)
    }

    func binding(for kind: ShortcutKind) -> ShortcutBinding {
        switch kind {
        case .pushToTalk: return pushToTalk
        case .toggle:     return toggle
        case .repaste:    return repaste
        case .cancel:     return cancel
        case .reEnhance:  return reEnhance
        }
    }

    func update(_ kind: ShortcutKind, to binding: ShortcutBinding) {
        Defaults.saveBinding(binding, for: kind)
        switch kind {
        case .pushToTalk: pushToTalk = binding
        case .toggle:     toggle = binding
        case .repaste:    repaste = binding
        case .cancel:     cancel = binding
        case .reEnhance:  reEnhance = binding
        }
        NotificationCenter.default.post(name: .shortcutBindingsChanged, object: nil)
    }

    func reset(_ kind: ShortcutKind) {
        update(kind, to: kind.defaultBinding)
    }

    func beginRecording(_ kind: ShortcutKind) {
        recording = kind
        NotificationCenter.default.post(
            name: .shortcutsRecordingChanged, object: nil,
            userInfo: ["active": true])
    }

    func endRecording() {
        guard recording != nil else { return }
        recording = nil
        NotificationCenter.default.post(
            name: .shortcutsRecordingChanged, object: nil,
            userInfo: ["active": false])
    }
}
