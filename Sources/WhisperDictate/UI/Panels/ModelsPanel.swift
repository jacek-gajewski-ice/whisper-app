import SwiftUI
import AppKit

struct ModelsPanel: View {
    @AppStorage(Defaults.modelPathKey) private var modelPath: String = Defaults.defaultModelPath
    @State private var models: [InstalledModel] = ModelRegistry.installed()
    @EnvironmentObject private var downloader: ModelDownloader

    private var resolvedPath: String { (modelPath as NSString).expandingTildeInPath }
    private var activeModelName: String {
        models.first { $0.url.path == resolvedPath }?.displayName
            ?? URL(fileURLWithPath: resolvedPath).lastPathComponent
    }
    private var available: [CatalogModel] {
        ModelRegistry.notInstalled(installed: models)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AI Models")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Choose the speech-to-text model that runs your transcriptions. Local models run on-device.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            activeModelCard

            HStack {
                Text("Local models")
                    .dsSmallCaps()
                Spacer()
                Button {
                    models = ModelRegistry.installed()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11))
                        Text("Refresh")
                    }
                }
                .buttonStyle(.darkBordered)
            }
            .padding(.top, 4)

            if models.isEmpty {
                emptyState
            } else {
                VStack(spacing: 8) {
                    ForEach(models) { m in
                        ModelCard(model: m, isActive: m.url.path == resolvedPath) {
                            modelPath = m.url.path
                        }
                    }
                }
            }

            if !available.isEmpty {
                HStack {
                    Text("Available to download")
                        .dsSmallCaps()
                    Spacer()
                }
                .padding(.top, 4)

                VStack(spacing: 8) {
                    ForEach(available) { c in
                        AvailableModelCard(
                            catalog: c,
                            state: downloadState(for: c),
                            onDownload: { downloader.start(c) },
                            onCancel:   { downloader.cancel(c.filename) }
                        )
                    }
                }
            }

            footerHint
        }
        .onChange(of: downloader.completedCount) {
            models = ModelRegistry.installed()
        }
    }

    private func downloadState(for c: CatalogModel) -> AvailableModelCard.DownloadState {
        if downloader.isDownloading(c.filename) {
            return .downloading(downloader.progressFor(c.filename))
        }
        if downloader.didFail(c.filename) {
            return .failed
        }
        return .idle
    }

    private var activeModelCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(LinearGradient.brand)
                    .frame(width: 44, height: 44)
                Circle()
                    .fill(Color.dsBg)
                    .padding(2)
                    .frame(width: 44, height: 44)
                Image(systemName: "cpu")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("CURRENTLY ACTIVE")
                    .font(.system(size: 10, weight: .medium))
                    .tracking(1.0)
                    .foregroundStyle(Color.dsText3)
                Text(activeModelName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "globe").font(.system(size: 10))
                        Text(Defaults.language.uppercased())
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.05))
                    .overlay(Capsule().strokeBorder(Color.dsHairline, lineWidth: 1))
                    .clipShape(Capsule())

                    Text(URL(fileURLWithPath: resolvedPath).path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.dsText3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            ZStack {
                Color.dsPanel
                LinearGradient(
                    colors: [Color.dsViolet.opacity(0.10), Color.dsCyan.opacity(0.06)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.dsHairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "cpu")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.dsText3)
            Text("No models found")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.dsText)
            Text("Pick one below to download, or drop a `.bin` into \(ModelRegistry.defaultDirectory.path) and refresh.")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText3)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .panelStyle()
    }

    private var footerHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsAccentLilac)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text("Add custom models")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Drop any whisper.cpp `.bin` into \(ModelRegistry.defaultDirectory.path) and it'll appear in Local models.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Reveal in Finder") {
                let dir = ModelRegistry.defaultDirectory
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                NSWorkspace.shared.activateFileViewerSelecting([dir])
            }
            .buttonStyle(.darkBordered)
        }
        .padding(14)
        .panelStyle()
        .padding(.top, 4)
    }
}

private struct ModelCard: View {
    let model: InstalledModel
    let isActive: Bool
    let onSwitch: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                HStack(spacing: 6) {
                    if let meta = model.metadata {
                        TagPill(tag: meta.tag)
                    }
                    if model.isIncomplete {
                        IncompletePill()
                    }
                    Text(model.sizeDisplay)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Color.dsText3)
                    Text(model.filename)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.dsText3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if model.isIncomplete {
                    Text("Delete the file and press Refresh to download it again.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.dsText3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                BarRow(label: "SPEED",    value: model.metadata?.speed)
                BarRow(label: "ACCURACY", value: model.metadata?.accuracy)
            }
            .frame(width: 200)

            HStack {
                Spacer()
                if isActive {
                    ActivePill()
                } else if !model.isIncomplete {
                    Button("Switch") { onSwitch() }
                        .buttonStyle(.darkBordered)
                }
            }
            .frame(width: 100)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .panelStyle()
    }
}

private struct AvailableModelCard: View {
    enum DownloadState {
        case idle
        case downloading(Double)
        case failed
    }

    let catalog: CatalogModel
    let state: DownloadState
    let onDownload: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(catalog.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                HStack(spacing: 6) {
                    TagPill(tag: catalog.tag)
                    Text(catalog.sizeDisplay)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Color.dsText3)
                    Text(catalog.filename)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.dsText3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                BarRow(label: "SPEED",    value: catalog.metadata.speed)
                BarRow(label: "ACCURACY", value: catalog.metadata.accuracy)
            }
            .frame(width: 200)

            actionView.frame(width: 130)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .panelStyle()
    }

    @ViewBuilder
    private var actionView: some View {
        switch state {
        case .idle:
            HStack {
                Spacer()
                Button(action: onDownload) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 11))
                        Text("Download")
                    }
                }
                .buttonStyle(.darkBordered)
            }
        case .downloading(let frac):
            VStack(alignment: .trailing, spacing: 4) {
                ProgressView(value: frac)
                    .progressViewStyle(.linear)
                    .tint(Color.dsAccentLilac)
                HStack {
                    Text("\(Int(frac * 100))%")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(Color.dsText3)
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.darkBordered)
                }
            }
        case .failed:
            HStack {
                Spacer()
                Button(action: onDownload) {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text("Retry")
                    }
                }
                .buttonStyle(.darkBordered)
            }
        }
    }
}

private struct TagPill: View {
    let tag: ModelTag
    var body: some View {
        Text(tag.label)
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(tag == .englishOnly ? Color.dsAccentSky : Color.dsAccentLilac)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((tag == .englishOnly ? Color.dsCyan : Color.dsViolet).opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

private struct IncompletePill: View {
    var body: some View {
        Text("Incomplete download")
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(Color.dsAmber)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.dsAmber.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

private struct BarRow: View {
    let label: String
    let value: Double?

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(Color.dsText3)
                .frame(width: 50, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.05))
                    if let v = value {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient.brand)
                            .frame(width: geo.size.width * CGFloat(v / 10))
                    }
                }
            }
            .frame(height: 4)
            Text(value.map { String(format: "%.1f", $0) } ?? "—")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Color.dsText)
                .frame(width: 28, alignment: .trailing)
        }
    }
}
