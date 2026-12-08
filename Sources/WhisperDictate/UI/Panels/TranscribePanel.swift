import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TranscribePanel: View {
    @EnvironmentObject private var job: FileTranscription

    private var transcribing: Bool { job.phase == .running }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Transcribe a file")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Drop audio or video and get a plain-text transcript.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    if let url = job.file {
                        miniPlayer(url: url)
                    } else {
                        dropZone
                    }
                    switch job.phase {
                    case .finished(let text) where !text.isEmpty:
                        resultPanel(text)
                    case .failed(let err):
                        errorPanel(err)
                    default:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity)

                rail
                    .frame(width: 220)
            }
        }
        // With no file picked, follow the dictation language as each visit used to.
        .onAppear { if job.file == nil { job.language = Defaults.language } }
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
                Text("Drop an audio or video file here")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("— OR —")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(Color.dsText3)
                    .padding(.vertical, 2)
                Text("Choose File")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(LinearGradient.brand)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(Transcriber.supportedExtensions.map { "." + $0 }.joined(separator: " · "))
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
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, Transcriber.isSupported(url) else { return false }
            job.select(url)
            return true
        }
    }

    // MARK: - Mini player

    private func miniPlayer(url: URL) -> some View {
        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let size = (attrs[.size] as? NSNumber)?.int64Value
        let sizeStr = size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient.brandSoft)
                    .frame(width: 36, height: 36)
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.dsAccentLilac)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.dsText)
                    .lineLimit(1)
                if transcribing {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Color.dsViolet)
                }
                Text("\(sizeStr)")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText3)
            }
            Button(action: job.start) {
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

            if transcribing {
                Button("Cancel", action: job.cancel)
                    .buttonStyle(.darkBordered)
            }

            Button(action: job.clear) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.darkBordered)
            .help("Remove file")
            .accessibilityLabel("Remove file")
        }
        .padding(14)
        .panelStyle()
    }

    private func resultPanel(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Transcript")
                    .dsSmallCaps()
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .buttonStyle(.darkBordered)
                Button("Save…") { save(text) }
                    .buttonStyle(.darkBordered)
            }
            Text(text)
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
                ForEach(Defaults.languageChoices(including: job.language), id: \.code) { choice in
                    Button(choice.label) { job.language = choice.code }
                }
            } label: {
                HStack {
                    Text(Defaults.languageChoices(including: job.language).first { $0.code == job.language }?.label ?? job.language)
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
                .contentShape(Rectangle())
            }
            // The borderless style replaces a custom label with its own title + icon; plain keeps it.
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        }
    }

    // MARK: - File picker / transcribe

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Transcriber.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            job.select(url)
        }
    }

    private func save(_ text: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = (job.file?.deletingPathExtension().lastPathComponent ?? "Transcript") + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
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
