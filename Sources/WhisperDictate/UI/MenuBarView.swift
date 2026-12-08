import SwiftUI

struct MenuBarView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var router: Router
    @EnvironmentObject private var shortcuts: ShortcutBindings
    @Environment(\.openWindow) private var openWindow

    @AppStorage(Defaults.enhanceTranscriptionKey) private var enhance: Bool = false
    @AppStorage(Defaults.languageKey) private var language: String = Defaults.defaultLanguage

    var body: some View {
        Text(controller.state.description)
            .font(.system(.body, design: .rounded))

        if let notice = visibleNotice {
            Text(notice)
                .font(.caption)
                .lineLimit(1)
        }

        Text("Hold \(pttSymbol) to dictate")
            .font(.caption)
            .foregroundStyle(.secondary)

        Divider()

        Button(controller.state == .recording ? "Stop & Transcribe" : "Start Recording (manual)") {
            controller.toggle()
        }
        .keyboardShortcut(.defaultAction)

        Button("Open WhisperDictate…") {
            showDashboard(openWindow)
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        Toggle("Enhance transcriptions", isOn: $enhance)

        Picker("Language", selection: $language) {
            ForEach(Defaults.languageChoices(including: language), id: \.code) { choice in
                Text(choice.label).tag(choice.code)
            }
        }

        if !controller.lastTranscript.isEmpty {
            Divider()
            Text("Last: \(snippet(controller.lastTranscript))")
                .lineLimit(1)
        }

        Divider()

        SettingsButton(router: router)

        Button("Quit WhisperDictate") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    // The error state already shows its own message in the status line.
    private var visibleNotice: String? {
        if case .error = controller.state { return nil }
        return controller.lastNotice
    }

    private func snippet(_ s: String) -> String {
        s.count > 40 ? String(s.prefix(40)) + "…" : s
    }

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }
}

/// "Settings…" (⌘,): opens the dashboard on its Settings page. Used by the
/// menu-bar dropdown and the app's main-menu command.
struct SettingsButton: View {
    let router: Router
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings…") {
            router.current = .settings
            showDashboard(openWindow)
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}

/// Brings the existing dashboard window to the front, or opens one when none
/// is showing. `openWindow` on a `WindowGroup` always creates a new window.
@MainActor
func showDashboard(_ openWindow: OpenWindowAction) {
    // A window closed with the red button can linger hidden in NSApp.windows; don't revive it.
    if let window = NSApp.windows.first(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    } else {
        openWindow(id: "WhisperDictate")
    }
}
