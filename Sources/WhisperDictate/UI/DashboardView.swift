import SwiftUI

struct DashboardView: View {
    @State private var status: SystemStatus = .current()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                checks
                howToUse
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { refresh() }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: status.allReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(status.allReady ? .green : .orange)
            VStack(alignment: .leading) {
                Text(status.allReady ? "Ready to dictate" : "Setup needed")
                    .font(.title)
                Text(status.allReady
                     ? "Hold left ⌥ anywhere to start dictating."
                     : "See the Setup tab to finish configuration.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                refresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
    }

    private var checks: some View {
        GroupBox("System checks") {
            VStack(spacing: 0) {
                row("whisper-cli", ok: status.whisperCliExists,
                    detail: status.whisperCliExists ? status.whisperCliPath : "Not found at \(status.whisperCliPath)")
                Divider()
                row("Whisper model", ok: status.modelExists,
                    detail: status.modelExists
                        ? "\(status.formattedModelSize) — \(status.modelPath)"
                        : "Missing: \(status.modelPath)")
                Divider()
                row("Microphone", ok: status.micGranted,
                    detail: status.micGranted ? "Granted" : "Not granted")
                Divider()
                row("Input Monitoring", ok: status.inputMonitoringGranted,
                    detail: status.inputMonitoringGranted ? "Granted" : "Not granted (left ⌥ won't trigger)")
                Divider()
                row("Accessibility (paste)", ok: status.axGranted,
                    detail: status.axGranted ? "Granted" : "Not granted (text won't auto-paste)")
                Divider()
                row("Code signing", ok: status.signingIdentity.contains("Self-signed"),
                    detail: status.signingIdentity)
            }
            .padding(.vertical, 4)
        }
    }

    private var howToUse: some View {
        GroupBox("How to dictate") {
            VStack(alignment: .leading, spacing: 6) {
                Text("• **Hold left ⌥** to record.")
                Text("• Speak.")
                Text("• **Release ⌥** — the transcript is pasted into the foreground app.")
                Text("• If auto-paste is disabled or Accessibility was denied, paste manually with **⌘V**.")
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func row(_ label: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? .green : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
    }

    private func refresh() { status = .current() }
}
