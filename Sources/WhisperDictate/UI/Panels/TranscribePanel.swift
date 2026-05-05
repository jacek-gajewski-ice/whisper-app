import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TranscribePanel: View {
    @State private var pickedFile: URL?
    @State private var transcribing = false
    @State private var resultText: String = ""
    @State private var errorText: String?

    @AppStorage(Defaults.languageKey) private var language: String = Defaults.defaultLanguage

    private let transcriber = Transcriber()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Transcribe a file")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Drop audio or video and get a transcript with timestamps in seconds.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    if let url = pickedFile {
                        miniPlayer(url: url)
                    } else {
                        dropZone
                    }
                    if !resultText.isEmpty {
                        resultPanel
                    } else if let err = errorText {
                        errorPanel(err)
                    }
                }
                .frame(maxWidth: .infinity)

                rail
                    .frame(width: 220)
            }
        }
    }

    // MARK: - Drop zone

    private var dropZone: some View {
        Button(action: pickFile) {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient.brandSoft)
                        .frame(width: 56, height: 56)
                    Image(systemName: "arrow.up.doc")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.dsAccentLilac)
                }
                Text("Drop audio or video files here")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("— OR —")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(Color.dsText3)
                    .padding(.vertical, 2)
                Text("Choose Files")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(LinearGradient.brand)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(".m4a · .mp3 · .wav · .flac · .mp4 · .mov · .webm")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.dsText3)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .padding(.horizontal, 32)
            .background(Color.dsViolet.opacity(0.025))
            .overlay(DashedBorder())
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Mini player

    private func miniPlayer(url: URL) -> some View {
        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let size = (attrs[.size] as? NSNumber)?.int64Value
        let sizeStr = size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient.brand)
                    .frame(width: 36, height: 36)
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.dsText)
                    .lineLimit(1)
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Color.dsViolet)
                Text("\(sizeStr)")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText3)
            }
            Button(action: { transcribe(url: url) }) {
                if transcribing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Transcribing…")
                    }
                } else {
                    Text("Transcribe")
                }
            }
            .buttonStyle(.brand)
            .disabled(transcribing)

            Button(action: { pickedFile = nil; resultText = ""; errorText = nil }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.darkBordered)
        }
        .padding(14)
        .panelStyle()
    }

    private var resultPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Transcript")
                .dsSmallCaps()
            Text(resultText)
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(14)
        .panelStyle()
    }

    private func errorPanel(_ msg: String) -> some View {
        Text(msg)
            .font(.system(size: 12))
            .foregroundStyle(Color.dsRose)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelStyle(stroke: Color.dsRose.opacity(0.3))
    }

    // MARK: - Right rail

    private var rail: some View {
        VStack(alignment: .leading, spacing: 14) {
            field(label: "Model", value: URL(fileURLWithPath: Defaults.modelPath).lastPathComponent)
            languagePicker
            field(label: "Output", value: "Plain text")
        }
        .padding(14)
        .panelStyle()
    }

    private func field(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).dsSmallCaps()
            HStack {
                Text(value)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.dsText3)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.white.opacity(0.03))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.dsHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var languagePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Language").dsSmallCaps()
            Menu {
                Button("Auto") { language = "auto" }
                Button("English") { language = "en" }
                Button("Polish")  { language = "pl" }
                Button("Spanish") { language = "es" }
                Button("French")  { language = "fr" }
                Button("German")  { language = "de" }
            } label: {
                HStack {
                    Text(language.isEmpty ? "Auto" : language.uppercased())
                        .font(.system(size: 12))
                        .foregroundStyle(Color.dsText)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.dsText3)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color.white.opacity(0.03))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
    }

    // MARK: - File picker / transcribe

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Audio, .mp3, .wav]
        if panel.runModal() == .OK, let url = panel.url {
            pickedFile = url
            resultText = ""
            errorText = nil
        }
    }

    private func transcribe(url: URL) {
        transcribing = true
        resultText = ""
        errorText = nil
        Task {
            do {
                let text = try await transcriber.transcribe(wav: url, settings: .fromDefaults())
                await MainActor.run {
                    resultText = text
                    transcribing = false
                }
            } catch {
                await MainActor.run {
                    errorText = error.localizedDescription
                    transcribing = false
                }
            }
        }
    }
}

private struct DashedBorder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(
                LinearGradient.brand,
                style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 8])
            )
    }
}
