import SwiftUI
import AppKit

struct SettingsPanel: View {
    @AppStorage(Defaults.autoPasteKey)              private var autoPaste: Bool = true
    @AppStorage(Defaults.restoreClipboardAfterPasteKey) private var restoreClipboard: Bool = true
    @AppStorage(Defaults.playSoundsKey)             private var playSounds: Bool = true
    @AppStorage(Defaults.enhanceTranscriptionKey)   private var enhance: Bool = false
    @AppStorage(Defaults.hapticFeedbackKey)         private var haptic: Bool = false
    @AppStorage(Defaults.captureOnKeyDownKey)       private var captureOnKeyDown: Bool = false
    @AppStorage(Defaults.vadEnabledKey)             private var vadEnabled: Bool = true
    @AppStorage(Defaults.historyRetentionDaysKey)   private var historyRetentionDays: Int = 0
    // Empty means no override: Defaults.whisperCliPath falls back to the bundled binary.
    @AppStorage(Defaults.whisperCliPathKey)         private var whisperCliPath: String = ""

    @State private var launchAtLogin: Bool = LaunchAtLogin.isEnabled

    @EnvironmentObject private var shortcuts: ShortcutBindings

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { newValue in
                LaunchAtLogin.set(newValue)
                launchAtLogin = LaunchAtLogin.isEnabled
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Behavior, shortcuts, and feedback.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            section("Shortcuts") {
                ShortcutRecorderRow(
                    kind: .pushToTalk,
                    title: "Push-to-dictate",
                    sub: "Hold to start recording, tap again to stop and paste."
                )
                DSHairline()
                toggleRow(title: "Start capturing on key press",
                          sub: "Records from the moment the push-to-talk key goes down, so the first word is not clipped. The microphone turns on briefly on every press of that key.",
                          isOn: $captureOnKeyDown)
                DSHairline()
                ShortcutRecorderRow(
                    kind: .toggle,
                    title: "Toggle dictation",
                    sub: "Press once to start, again to stop."
                )
            }

            section("Additional Shortcuts") {
                ShortcutRecorderRow(
                    kind: .repaste,
                    title: "Re-paste last transcription",
                    sub: "Useful for quick edits across windows."
                )
                DSHairline()
                ShortcutRecorderRow(
                    kind: .cancel,
                    title: "Cancel current recording",
                    sub: "Stops recording or transcription without pasting."
                )
                DSHairline()
                ShortcutRecorderRow(
                    kind: .reEnhance,
                    title: "Re-enhance last transcription",
                    sub: "Re-runs the active prompt against your last raw transcript."
                )
            }

            section("Recording Feedback") {
                toggleRow(title: "Sound cue on start & stop", sub: "A subtle blip when recording begins and ends.", isOn: $playSounds)
                DSHairline()
                toggleRow(title: "Haptic tap on Magic Trackpad", sub: "Requires a Force Touch trackpad.", isOn: $haptic)
                DSHairline()
                toggleRow(title: "Auto-enhance every transcription", sub: "Apply the active enhancement style automatically.", isOn: $enhance)
            }

            section("Behavior") {
                toggleRow(title: "Auto-paste after dictation", sub: "Synthesize ⌘V into the foreground app.", isOn: $autoPaste)
                DSHairline()
                toggleRow(title: "Restore clipboard after pasting",
                          sub: "Puts back what was on the clipboard once the transcript has been pasted. The re-paste shortcut still works.",
                          isOn: $restoreClipboard)
                DSHairline()
                toggleRow(title: "Launch at login", sub: "Start WhisperDictate automatically when you log in.", isOn: launchAtLoginBinding)
                DSHairline()
                historyRetentionRow
                DSHairline()
                toggleRow(title: "Skip silence (voice activity detection)", sub: vadSubtitle, isOn: $vadEnabled)
                DSHairline()
                whisperCliRow
            }
        }
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
        .onDisappear { shortcuts.endRecording() }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.dsText3)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)

            content()
        }
        .panelStyle()
    }

    private var vadSubtitle: String {
        if let model = ModelRegistry.vadModel(in: ModelRegistry.defaultDirectory) {
            return "Transcribes only the parts with speech, for dictation and files. Using \(model.lastPathComponent)."
        }
        return "No Silero model (ggml-silero-*.bin) found in ~/.local/share/whisper, so this has no effect."
    }

    private var historyRetentionRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep history")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text("Older transcriptions are deleted at launch and after each new one.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            Spacer()
            Picker("Keep history", selection: $historyRetentionDays) {
                Text("Forever").tag(0)
                Text("30 days").tag(30)
                Text("90 days").tag(90)
                Text("1 year").tag(365)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var whisperCliRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("whisper-cli override")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text("Leave empty to use the whisper-cli bundled in the app (Homebrew's when running outside the bundle).")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            HStack(spacing: 8) {
                TextField(Defaults.defaultWhisperCliPath, text: $whisperCliPath)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.dsText)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.dsHairline, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Button("Browse…") { pickWhisperCli() }
                    .buttonStyle(.darkBordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func pickWhisperCli() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url { whisperCliPath = url.path }
    }

    private func toggleRow(title: String, sub: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            Spacer()
            DSToggle(label: title, isOn: isOn)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Shortcut recorder row

private struct ShortcutRecorderRow: View {
    @EnvironmentObject var shortcuts: ShortcutBindings
    let kind: ShortcutKind
    let title: String
    let sub: String

    @State private var localMonitor: Any?
    @State private var hover = false

    private var binding: ShortcutBinding { shortcuts.binding(for: kind) }
    private var isRecording: Bool { shortcuts.recording == kind }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text(isRecording ? recordingHint : sub)
                    .font(.system(size: 11))
                    .foregroundStyle(isRecording ? Color.dsAccentLilac : Color.dsText3)
            }
            Spacer()

            // The row is tapped, not a Button; the reset button stays a separate element.
            pill
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title) shortcut")
                .accessibilityValue(isRecording ? "Recording, press the new shortcut"
                                                : (binding.displayKeys.isEmpty ? "Not set" : binding.displayKeys.joined()))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { togglePill() }

            if binding != kind.defaultBinding {
                Button { shortcuts.reset(kind) } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.darkBordered)
                .help("Reset to default")
                .accessibilityLabel("Reset \(title) to default")
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { togglePill() }
        .help(isRecording ? "Press the new shortcut, or click to cancel"
                          : "Click to record a new shortcut")
        .onChange(of: shortcuts.recording) { _, new in
            if new == kind { installMonitor() } else { removeMonitor() }
        }
        .onDisappear {
            if isRecording { shortcuts.endRecording() }
            removeMonitor()
        }
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isRecording {
            Color.dsViolet.opacity(0.05)
        } else if hover {
            Color.white.opacity(0.025)
        } else {
            Color.clear
        }
    }

    private var recordingHint: String {
        if kind.allowsBareModifier {
            return "Press a modifier (⌥, ⌃, ⌘, ⇧). Click to cancel."
        }
        return kind.requiresModifier
            ? "Press the shortcut. Esc cancels."
            : "Press a key. Esc cancels."
    }

    @ViewBuilder
    private var pill: some View {
        if isRecording {
            HStack(spacing: 4) { KeyCap(label: "…") }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.dsViolet.opacity(0.18))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(LinearGradient.brand, lineWidth: 1.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            ShortcutPill(keys: binding.displayKeys.isEmpty ? ["—"] : binding.displayKeys)
        }
    }

    private func togglePill() {
        if isRecording {
            shortcuts.endRecording()
        } else {
            shortcuts.beginRecording(kind)
        }
    }

    private func installMonitor() {
        removeMonitor()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event)
        }
    }

    private func removeMonitor() {
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        let raw = event.modifierFlags.rawValue
        let modOnly = raw & ShortcutBinding.modBits
        let captured = raw & ShortcutBinding.relevantBits
        switch event.type {
        case .flagsChanged:
            guard kind.allowsBareModifier else { return nil }
            guard hasExactlyOneModifier(modOnly) else { return nil }
            shortcuts.update(kind, to: ShortcutBinding(
                keyCode: ShortcutBinding.bareModifierKeyCode,
                modifierFlags: captured,
                keyLabel: nil
            ))
            shortcuts.endRecording()
            return nil

        case .keyDown:
            // Esc with no modifiers cancels, except when re-binding cancel itself.
            if event.keyCode == 0x35 && modOnly == 0 && kind != .cancel {
                shortcuts.endRecording()
                return nil
            }
            if kind.requiresModifier && modOnly == 0 {
                return nil
            }
            // PTT only matches a bare modifier; a key binding would never fire.
            if kind.allowsBareModifier {
                return nil
            }
            shortcuts.update(kind, to: ShortcutBinding(
                keyCode: event.keyCode,
                modifierFlags: captured,
                keyLabel: keyLabel(for: event)
            ))
            shortcuts.endRecording()
            return nil

        default:
            return event
        }
    }

    /// Exactly one of ⌃ / ⌥ / ⇧ / ⌘ device-independent bits set.
    private func hasExactlyOneModifier(_ modOnly: UInt) -> Bool {
        let bits: [UInt] = [
            ShortcutBinding.bitControl,
            ShortcutBinding.bitOption,
            ShortcutBinding.bitShift,
            ShortcutBinding.bitCommand,
        ]
        return bits.filter { modOnly & $0 != 0 }.count == 1
    }

    private func keyLabel(for event: NSEvent) -> String {
        if let s = SpecialKeyLabel.label(for: event.keyCode) { return s }
        let raw = (event.charactersIgnoringModifiers ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return raw.isEmpty ? "Key \(event.keyCode)" : raw
    }
}

private enum SpecialKeyLabel {
    static func label(for kc: UInt16) -> String? {
        switch kc {
        case 0x35: return "Esc"
        case 0x33: return "⌫"
        case 0x75: return "⌦"
        case 0x24: return "↩"
        case 0x4C: return "⌤"
        case 0x30: return "Tab"
        case 0x31: return "Space"
        case 0x7E: return "↑"
        case 0x7D: return "↓"
        case 0x7C: return "→"
        case 0x7B: return "←"
        case 0x7A: return "F1"
        case 0x78: return "F2"
        case 0x63: return "F3"
        case 0x76: return "F4"
        case 0x60: return "F5"
        case 0x61: return "F6"
        case 0x62: return "F7"
        case 0x64: return "F8"
        case 0x65: return "F9"
        case 0x6D: return "F10"
        case 0x67: return "F11"
        case 0x6F: return "F12"
        default:   return nil
        }
    }
}
