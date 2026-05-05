import SwiftUI
import AppKit

struct SetupGuideView: View {
    @State private var status: SystemStatus = .current()
    @State private var modelDownloading = false
    @State private var downloadError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Get started").font(.largeTitle).fontWeight(.semibold)
                Text("Run through these steps once. Most take less than a minute.")
                    .foregroundStyle(.secondary)

                step(1,
                     title: "Install whisper.cpp",
                     done: status.whisperCliExists,
                     doneText: "Installed at \(status.whisperCliPath)") {
                    Text("Open Terminal and run:")
                    copyableCommand("brew install whisper-cpp")
                    Text("Don't have Homebrew? Install it from [brew.sh](https://brew.sh).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                step(2,
                     title: "Download a Whisper model",
                     done: status.modelExists,
                     doneText: status.modelExists ? "Loaded — \(status.formattedModelSize)" : "") {
                    Text("The default is `large-v3-turbo` (~1.5 GB). Either:")
                    HStack {
                        Button {
                            openURLString(Defaults.modelDownloadURL)
                        } label: {
                            Label("Download in browser", systemImage: "arrow.down.circle")
                        }
                        Button {
                            downloadModel()
                        } label: {
                            Label(modelDownloading ? "Downloading…" : "Download from app",
                                  systemImage: "tray.and.arrow.down")
                        }
                        .disabled(modelDownloading)
                    }
                    if let err = downloadError {
                        Text("Download failed: \(err)").font(.caption).foregroundStyle(.red)
                    }
                    Text("Save to: `\(status.modelPath)`")
                        .font(.caption)
                        .textSelection(.enabled)
                    Text("Or run in Terminal:").padding(.top, 4)
                    copyableCommand("mkdir -p ~/.local/share/whisper && curl -L -o ~/.local/share/whisper/ggml-large-v3-turbo.bin \(Defaults.modelDownloadURL)")
                }

                step(3,
                     title: "Grant Microphone access",
                     done: status.micGranted,
                     doneText: "Granted") {
                    Text("Used to capture your voice while you hold left ⌥.")
                    Button("Request Microphone access") {
                        Permissions.requestMicrophone { _ in refresh() }
                    }
                }

                step(4,
                     title: "Grant Input Monitoring",
                     done: status.inputMonitoringGranted,
                     doneText: "Granted") {
                    Text("Used to detect the left-⌥ press/release globally.")
                    HStack {
                        Button("Request access") {
                            Permissions.requestInputMonitoring()
                            refreshAfterDelay()
                        }
                        Button("Open System Settings") {
                            SystemSettings.openPrivacyPane(.inputMonitoring)
                        }
                    }
                    Text("After granting, **quit and relaunch** the app — Input Monitoring requires a restart.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                step(5,
                     title: "Grant Accessibility (auto-paste)",
                     done: status.axGranted,
                     doneText: "Granted") {
                    Text("Used to synthesize ⌘V and paste the transcript automatically.")
                    HStack {
                        Button("Request access") {
                            Permissions.requestAccessibility()
                            refreshAfterDelay()
                        }
                        Button("Open System Settings") {
                            SystemSettings.openPrivacyPane(.accessibility)
                        }
                    }
                    Text("Also requires app restart after granting.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                step(6,
                     title: "(Recommended) Stable code-signing",
                     done: status.signingIdentity.contains("Self-signed"),
                     doneText: status.signingIdentity) {
                    Text("Without a stable signing identity, every rebuild changes the binary's `cdhash` and macOS will re-prompt for permissions. The setup-cert.sh script creates a self-signed cert in your login keychain so grants persist.")
                    copyableCommand("~/Projects/whisper-app/setup-cert.sh && ~/Projects/whisper-app/build.sh")
                }

                GroupBox("Share with someone else") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Two practical options. See README → *Sharing the app* for full details.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("**Source (recommended):** the recipient runs `setup-cert.sh` + `build.sh` themselves. Clean TCC trust, full rebuild capability.")
                        copyableCommand("tar --exclude='whisper-app/.build' --exclude='whisper-app/WhisperDictate.app' -czf whisper-app.tar.gz -C ~/Projects whisper-app/")

                        Text("**Pre-built:** zip the bundle, send it. Recipient strips quarantine then right-click → Open.")
                            .padding(.top, 4)
                        copyableCommand("ditto -c -k --sequesterRsrc --keepParent ~/Projects/whisper-app/WhisperDictate.app ~/Desktop/WhisperDictate.zip")
                        Text("Recipient runs:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        copyableCommand("xattr -dr com.apple.quarantine /Applications/WhisperDictate.app")

                        Text("Heads-up: pre-built binaries are arch-specific (Apple Silicon vs. Intel). For universal: `swift build -c release --arch arm64 --arch x86_64`.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                    .padding(.vertical, 6)
                }

                HStack {
                    Spacer()
                    Button {
                        refresh()
                    } label: {
                        Label("Refresh status", systemImage: "arrow.clockwise")
                    }
                }
                .padding(.top, 8)
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { refresh() }
    }

    @ViewBuilder
    private func step<Body: View>(_ number: Int,
                                  title: String,
                                  done: Bool,
                                  doneText: String,
                                  @ViewBuilder content: () -> Body) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                        .foregroundStyle(done ? .green : .accentColor)
                        .font(.title2)
                    Text(title).font(.headline)
                    Spacer()
                    if done && !doneText.isEmpty {
                        Text(doneText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if !done {
                    VStack(alignment: .leading, spacing: 6) {
                        content()
                    }
                    .padding(.leading, 32)
                }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private func copyableCommand(_ command: String) -> some View {
        HStack {
            Text(command)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(6)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy")
        }
    }

    private func openURLString(_ urlString: String) {
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }

    private func refresh() { status = .current() }

    private func refreshAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { refresh() }
    }

    private func downloadModel() {
        guard let url = URL(string: Defaults.modelDownloadURL) else { return }
        let dest = URL(fileURLWithPath: status.modelPath)
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)

        downloadError = nil
        modelDownloading = true
        URLSession.shared.downloadTask(with: url) { tmpURL, response, error in
            DispatchQueue.main.async {
                defer { modelDownloading = false; refresh() }

                if let error {
                    downloadError = error.localizedDescription
                    return
                }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    downloadError = "HTTP \(http.statusCode) from \(url.absoluteString)"
                    return
                }
                guard let tmpURL else {
                    downloadError = "Download finished without a file"
                    return
                }
                do {
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.moveItem(at: tmpURL, to: dest)
                } catch {
                    downloadError = "Save failed: \(error.localizedDescription)"
                }
            }
        }.resume()
    }
}
