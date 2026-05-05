import SwiftUI
import AppKit

struct AboutView: View {
    @State private var status: SystemStatus = .current()

    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    private let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    private let bundleId = Bundle.main.bundleIdentifier ?? "?"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Image(systemName: "mic.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading) {
                        Text("WhisperDictate").font(.largeTitle).fontWeight(.semibold)
                        Text("Local-first dictation for macOS")
                            .foregroundStyle(.secondary)
                    }
                }

                GroupBox("Version") {
                    keyValue("Version", "\(version) (build \(build))")
                    keyValue("Bundle ID", bundleId)
                    keyValue("Code signing", status.signingIdentity)
                    keyValue("Bundle path", Bundle.main.bundlePath)
                }

                GroupBox("Engine") {
                    keyValue("whisper-cli", status.whisperCliPath)
                    keyValue("Model", status.modelPath)
                    keyValue("Model size", status.formattedModelSize)
                }

                GroupBox("Source") {
                    HStack {
                        Button {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Projects/whisper-app"))
                        } label: {
                            Label("Open project folder", systemImage: "folder")
                        }
                        Button {
                            if let url = URL(string: "https://github.com/ggerganov/whisper.cpp") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label("whisper.cpp on GitHub", systemImage: "link")
                        }
                    }
                }
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { status = .current() }
    }

    @ViewBuilder
    private func keyValue(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Spacer()
        }
        .padding(.vertical, 2)
    }
}
