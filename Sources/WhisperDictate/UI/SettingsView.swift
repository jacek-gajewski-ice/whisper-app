import SwiftUI
import AppKit
import AVFoundation

struct SettingsView: View {
    @AppStorage(Defaults.modelPathKey) private var modelPath: String = Defaults.defaultModelPath.expandingTildeInPath
    @AppStorage(Defaults.whisperCliPathKey) private var whisperCliPath: String = Defaults.defaultWhisperCliPath
    @AppStorage(Defaults.languageKey) private var language: String = Defaults.defaultLanguage
    @AppStorage(Defaults.autoPasteKey) private var autoPaste: Bool = true
    @AppStorage(Defaults.playSoundsKey) private var playSounds: Bool = true

    @EnvironmentObject private var shortcuts: ShortcutBindings

    @State private var micStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var axTrusted: Bool = Permissions.accessibilityGranted
    @State private var inputMonitoringGranted: Bool = Permissions.inputMonitoringGranted

    var body: some View {
        Form {
            Section("Trigger") {
                HStack(alignment: .top) {
                    Image(systemName: "keyboard")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hold \(pttSymbol) to dictate")
                        Text("Press and hold to record, release to transcribe & paste.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Engine") {
                HStack {
                    TextField("Model path", text: $modelPath)
                    Button("Browse…") { pickFile(showsHidden: true) { modelPath = $0 } }
                }
                HStack {
                    TextField("whisper-cli path", text: $whisperCliPath)
                    Button("Browse…") { pickFile(showsHidden: true) { whisperCliPath = $0 } }
                }
                Picker("Language", selection: $language) {
                    Text("Polish (pl)").tag("pl")
                    Text("English (en)").tag("en")
                    Text("Auto-detect").tag("auto")
                }
                .pickerStyle(.menu)
            }

            Section("Behavior") {
                Toggle("Auto-paste after transcription", isOn: $autoPaste)
                Toggle("Play start/stop sounds", isOn: $playSounds)
            }

            Section("Permissions") {
                permissionRow(label: "Microphone",
                              pane: .microphone,
                              ok: micStatus == .authorized,
                              statusText: micStatusText) {
                    Permissions.requestMicrophone { _ in refreshStatuses() }
                }
                permissionRow(label: "Input Monitoring (push-to-talk)",
                              pane: .inputMonitoring,
                              ok: inputMonitoringGranted,
                              statusText: inputMonitoringGranted ? "Granted" : "Not granted") {
                    Permissions.requestInputMonitoring()
                    refreshAfterDelay()
                }
                permissionRow(label: "Accessibility (paste)",
                              pane: .accessibility,
                              ok: axTrusted,
                              statusText: axTrusted ? "Granted" : "Not granted") {
                    Permissions.requestAccessibility()
                    refreshAfterDelay()
                }
                Button("Refresh status") { refreshStatuses() }
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { refreshStatuses() }
    }

    @ViewBuilder
    private func permissionRow(label: String,
                               pane: PrivacyPane,
                               ok: Bool,
                               statusText: String,
                               onRequest: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(label)
            Spacer()
            Text(statusText).foregroundStyle(.secondary)
            if !ok {
                Button("Open System Settings") {
                    SystemSettings.openPrivacyPane(pane)
                    onRequest()
                }
            }
        }
    }

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }

    private var micStatusText: String {
        switch micStatus {
        case .authorized: return "Granted"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }

    private func refreshStatuses() {
        micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        axTrusted = Permissions.accessibilityGranted
        inputMonitoringGranted = Permissions.inputMonitoringGranted
    }

    private func refreshAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { refreshStatuses() }
    }

    private func pickFile(showsHidden: Bool, _ assign: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = showsHidden
        if panel.runModal() == .OK, let url = panel.url { assign(url.path) }
    }
}
