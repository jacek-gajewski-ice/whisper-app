import SwiftUI

struct MenuBarView: View {
    @ObservedObject var controller: DictationController
    @EnvironmentObject private var shortcuts: ShortcutBindings
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    @AppStorage(Defaults.enhanceTranscriptionKey) private var enhance: Bool = false
    @AppStorage(Defaults.languageKey) private var language: String = Defaults.defaultLanguage

    var body: some View {
        Text(controller.state.description)
            .font(.system(.body, design: .rounded))

        Text("Hold \(pttSymbol) to dictate")
            .font(.caption)
            .foregroundStyle(.secondary)

        Divider()

        Button(controller.state == .recording ? "Stop & Transcribe" : "Start Recording (manual)") {
            controller.toggle()
        }
        .keyboardShortcut(.defaultAction)

        Button("Open WhisperDictate…") {
            openWindow(id: "WhisperDictate")
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        Toggle("Enhance transcriptions", isOn: $enhance)

        Picker("Language", selection: $language) {
            Text("Polish").tag("pl")
            Text("English").tag("en")
            Text("Auto-detect").tag("auto")
        }

        if !controller.lastTranscript.isEmpty {
            Divider()
            Text("Last: \(snippet(controller.lastTranscript))")
                .lineLimit(1)
        }

        Divider()

        Button("Settings…") {
            openSettings()
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Quit WhisperDictate") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func snippet(_ s: String) -> String {
        s.count > 40 ? String(s.prefix(40)) + "…" : s
    }

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }
}
