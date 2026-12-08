import Foundation

enum ModelTag: String {
    case englishOnly, multilingual

    var label: String {
        switch self {
        case .englishOnly:  return "English-only"
        case .multilingual: return "Multilingual"
        }
    }
}

/// Static metadata for known whisper.cpp models. Numbers are estimates so
/// the existing UI bars stay meaningful — they're not benchmarks.
struct ModelMetadata: Hashable {
    let displayName: String
    let speed: Double          // 0–10
    let accuracy: Double       // 0–10
    let englishOnly: Bool

    var tag: ModelTag { englishOnly ? .englishOnly : .multilingual }
}

/// A whisper model file installed on disk.
struct InstalledModel: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let sizeBytes: Int64
    let metadata: ModelMetadata?
    let isIncomplete: Bool

    var filename: String { url.lastPathComponent }
    var displayName: String { metadata?.displayName ?? filename }

    var sizeDisplay: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

/// A catalog entry — a model we know about that may or may not be installed.
/// Surfaces in the "Available to download" list when the matching `.bin` is
/// not present in `defaultDirectory`.
struct CatalogModel: Identifiable, Hashable {
    let filename: String
    let metadata: ModelMetadata
    let sizeBytes: Int64

    var id: String { filename }
    var displayName: String { metadata.displayName }
    var tag: ModelTag { metadata.tag }

    var sizeDisplay: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var downloadURL: URL {
        URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(filename)")!
    }
}

enum ModelRegistry {
    /// Where whisper.cpp's downloader (and our README) drops `.bin` models.
    static var defaultDirectory: URL {
        URL(fileURLWithPath: ("~/.local/share/whisper" as NSString).expandingTildeInPath)
    }

    /// Canonical whisper.cpp models hosted on Hugging Face. Order matters:
    /// most-specific filename patterns first so substring matching in
    /// `metadata(for:)` resolves to the right entry (e.g. `large-v3-turbo`
    /// before `large-v3`). Sizes are approximate (file sizes on HF as of
    /// late 2024) and used only for the "before download" UI.
    static let availableModels: [CatalogModel] = [
        CatalogModel(filename: "ggml-large-v3-turbo.bin",
                     metadata: ModelMetadata(displayName: "Large v3 Turbo",       speed: 7.5, accuracy: 9.5, englishOnly: false),
                     sizeBytes: 1_624_555_275),
        CatalogModel(filename: "ggml-large-v3.bin",
                     metadata: ModelMetadata(displayName: "Large v3",             speed: 5.0, accuracy: 9.7, englishOnly: false),
                     sizeBytes: 3_094_623_055),
        CatalogModel(filename: "ggml-medium.en.bin",
                     metadata: ModelMetadata(displayName: "Medium English",       speed: 6.2, accuracy: 9.1, englishOnly: true),
                     sizeBytes: 1_533_763_059),
        CatalogModel(filename: "ggml-medium.bin",
                     metadata: ModelMetadata(displayName: "Medium Multilingual",  speed: 6.0, accuracy: 9.0, englishOnly: false),
                     sizeBytes: 1_533_763_059),
        CatalogModel(filename: "ggml-small.en.bin",
                     metadata: ModelMetadata(displayName: "Small English",        speed: 8.0, accuracy: 8.0, englishOnly: true),
                     sizeBytes: 488_021_179),
        CatalogModel(filename: "ggml-small.bin",
                     metadata: ModelMetadata(displayName: "Small Multilingual",   speed: 8.8, accuracy: 8.2, englishOnly: false),
                     sizeBytes: 488_021_179),
        CatalogModel(filename: "ggml-base.en.bin",
                     metadata: ModelMetadata(displayName: "Base English",         speed: 8.5, accuracy: 7.5, englishOnly: true),
                     sizeBytes: 147_964_211),
        CatalogModel(filename: "ggml-base.bin",
                     metadata: ModelMetadata(displayName: "Base Multilingual",    speed: 8.7, accuracy: 7.6, englishOnly: false),
                     sizeBytes: 147_964_211),
        CatalogModel(filename: "ggml-tiny.en.bin",
                     metadata: ModelMetadata(displayName: "Tiny English",         speed: 9.6, accuracy: 6.4, englishOnly: true),
                     sizeBytes: 77_703_887),
        CatalogModel(filename: "ggml-tiny.bin",
                     metadata: ModelMetadata(displayName: "Tiny Multilingual",    speed: 9.7, accuracy: 6.0, englishOnly: false),
                     sizeBytes: 77_703_887),
    ]

    /// Every `*.bin` in `defaultDirectory`, plus the configured Defaults.modelPath
    /// if it lives elsewhere (so a user pointing at a custom path doesn't lose it).
    static func installed() -> [InstalledModel] {
        var seen = Set<String>()
        var out: [InstalledModel] = []

        for url in scan(directory: defaultDirectory) where seen.insert(url.path).inserted {
            out.append(makeModel(url: url))
        }

        let configured = URL(fileURLWithPath: Defaults.modelPath)
        if FileManager.default.fileExists(atPath: configured.path),
           !isVADFile(configured.lastPathComponent),
           seen.insert(configured.path).inserted {
            out.append(makeModel(url: configured))
        }

        return out.sorted { $0.displayName < $1.displayName }
    }

    /// Catalog entries whose canonical filename is not currently on disk.
    static func notInstalled(installed: [InstalledModel]) -> [CatalogModel] {
        let installedNames = Set(installed.map { $0.filename.lowercased() })
        return availableModels.filter { !installedNames.contains($0.filename.lowercased()) }
    }

    static func scan(directory: URL) -> [URL] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return []
        }
        return contents.filter { $0.pathExtension.lowercased() == "bin" && !isVADFile($0.lastPathComponent) }
    }

    /// Silero voice-activity-detection weights share the models folder but are not speech-to-text models.
    static func isVADFile(_ filename: String) -> Bool {
        let lower = filename.lowercased()
        return lower.hasPrefix("ggml-silero-") && lower.hasSuffix(".bin")
    }

    /// The Silero VAD model whisper-cli should use: the last `ggml-silero-*.bin` in `directory` by name.
    static func vadModel(in directory: URL) -> URL? {
        let contents = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return contents.filter { isVADFile($0.lastPathComponent) }
            .max { $0.lastPathComponent < $1.lastPathComponent }
    }

    // Catalog sizes are approximate, but real files sit within ~0.1% of them; a truncated download falls far below.
    static let incompleteSizeRatio = 0.9

    /// True when `filename` is exactly a catalog file and is clearly smaller than the catalog says.
    static func isIncomplete(filename: String, sizeBytes: Int64) -> Bool {
        let lower = filename.lowercased()
        guard let entry = availableModels.first(where: { $0.filename.lowercased() == lower }) else {
            return false
        }
        return Double(sizeBytes) < Double(entry.sizeBytes) * incompleteSizeRatio
    }

    private static func makeModel(url: URL) -> InstalledModel {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return InstalledModel(url: url, sizeBytes: size, metadata: metadata(for: url.lastPathComponent),
                              isIncomplete: isIncomplete(filename: url.lastPathComponent, sizeBytes: size))
    }

    /// Match an arbitrary filename against catalog entries. Tries an exact
    /// filename match first, then falls back to substring matching using a
    /// stripped key (sans `ggml-` prefix and `.bin` suffix). The catalog is
    /// already ordered most-specific-first.
    static func metadata(for filename: String) -> ModelMetadata? {
        let lower = filename.lowercased()
        if let exact = availableModels.first(where: { $0.filename.lowercased() == lower }) {
            return exact.metadata
        }
        for cm in availableModels {
            let key = cm.filename
                .replacingOccurrences(of: "ggml-", with: "")
                .replacingOccurrences(of: ".bin", with: "")
                .lowercased()
            if lower.contains(key) { return cm.metadata }
        }
        return nil
    }
}
