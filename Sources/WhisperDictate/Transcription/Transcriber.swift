import Foundation
import OSLog

struct TranscriberSettings {
    var whisperCliPath: String
    var modelPath: String
    var language: String   // ISO code, or "auto" for whisper's auto-detect
    var vadModelPath: String? = nil   // Silero model; nil runs whisper without --vad

    static func fromDefaults() -> TranscriberSettings {
        TranscriberSettings(
            whisperCliPath: Defaults.whisperCliPath,
            modelPath: Defaults.modelPath,
            language: Defaults.language,
            vadModelPath: Defaults.vadEnabled ? ModelRegistry.vadModel(in: ModelRegistry.defaultDirectory)?.path : nil
        )
    }
}

enum TranscriberError: LocalizedError {
    case binaryMissing(String)
    case modelMissing(String)
    case wavMissing(String)
    case nonZeroExit(Int32, String)
    case noOutput(stderr: String)
    case conversionFailed(file: String, stderr: String)

    var errorDescription: String? {
        switch self {
        case .binaryMissing(let p): return "whisper-cli not found at \(p)"
        case .modelMissing(let p): return "Model not found at \(p)"
        case .wavMissing(let p): return "Recording missing at \(p)"
        case .nonZeroExit(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "whisper-cli exited \(code): \(trimmed)"
        case .noOutput(let stderr):
            // stderr is mostly model-loading log; whisper-cli prefixes the real failure with "error:".
            let lines = stderr.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let errors = lines.filter { $0.lowercased().hasPrefix("error:") }
                .map { $0.dropFirst("error:".count).trimmingCharacters(in: .whitespaces) }
            let reason = errors.isEmpty ? lines.last : errors.joined(separator: "; ")
            return reason.map { "No transcript produced: \($0)" } ?? "No transcript produced"
        case .conversionFailed(let file, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "Error: ", with: "")
            return "Could not convert \(file) to WAV: \(trimmed)"
        }
    }
}

final class Transcriber {
    private let log = Log.category("Transcribe")

    /// File types the Transcribe panel accepts; anything outside `whisperReadable` goes through afconvert.
    static let supportedExtensions = ["m4a", "mp3", "wav", "flac", "aiff", "mp4", "mov"]
    private static let whisperReadable: Set<String> = ["wav", "mp3", "flac"]

    static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func needsConversion(_ url: URL) -> Bool {
        !whisperReadable.contains(url.pathExtension.lowercased())
    }

    /// Decodes `input` (audio, or a movie's audio track) to the 16 kHz mono 16-bit WAV whisper expects.
    func convertToWav(_ input: URL, to output: URL) async throws {
        let result = try await run(
            executable: "/usr/bin/afconvert",
            // Without --mix, -c 1 keeps only the first channel of uncompressed stereo input.
            arguments: ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", "--mix", input.path, output.path]
        )
        if result.terminationStatus != 0 {
            throw TranscriberError.conversionFailed(file: input.lastPathComponent, stderr: result.stderr)
        }
    }

    func transcribe(wav: URL, settings: TranscriberSettings, layout: Layout = .singleLine) async throws -> String {
        guard FileManager.default.fileExists(atPath: settings.whisperCliPath) else {
            throw TranscriberError.binaryMissing(settings.whisperCliPath)
        }
        guard FileManager.default.fileExists(atPath: settings.modelPath) else {
            throw TranscriberError.modelMissing(settings.modelPath)
        }
        guard FileManager.default.fileExists(atPath: wav.path) else {
            throw TranscriberError.wavMissing(wav.path)
        }

        // Output goes to our cache dir so a user's sibling .txt is never overwritten.
        let outDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        // A user's file named like the dictation's recording.* must not share its cache names.
        let isUserFile = wav.deletingLastPathComponent().standardizedFileURL != outDir.standardizedFileURL
        let stem = isUserFile ? "file-\(UUID().uuidString)" : wav.deletingPathExtension().lastPathComponent
        let outPrefix = outDir.appendingPathComponent(stem).path
        let txtURL = URL(fileURLWithPath: outPrefix + ".txt")
        // whisper-cli exits 0 on unreadable input; a stale .txt would pass as its result.
        try? FileManager.default.removeItem(at: txtURL)

        var input = wav
        if Self.needsConversion(wav) {
            input = outDir.appendingPathComponent(stem + ".wav")
        }
        defer {
            if input != wav { try? FileManager.default.removeItem(at: input) }
            if isUserFile { try? FileManager.default.removeItem(at: txtURL) }
        }
        if input != wav {
            try await convertToWav(wav, to: input)
        }

        let rules = Defaults.loadDictionaryRules() ?? []
        var args: [String] = [
            "-m", settings.modelPath,
            "-t", String(Self.threadCount(performanceCores: Self.performanceCoreCount(),
                                          activeProcessors: ProcessInfo.processInfo.activeProcessorCount)),
            "-nt", "-np",
            "-otxt", "-of", outPrefix,
            "-f", input.path
        ]
        // Always pass -l: whisper-cli defaults to "en", which force-translates
        // non-English speech instead of detecting it. "auto" is its detect keyword.
        args.insert(contentsOf: ["-l", settings.language], at: 0)
        // On no detected speech, whisper-cli (1.9.4) still writes an empty .txt, so noOutput keeps meaning unreadable input.
        if let vad = settings.vadModelPath {
            args += ["--vad", "-vm", vad]
        }
        let prompt = Self.vocabularyPrompt(from: rules)
        if !prompt.isEmpty {
            args += ["--prompt", prompt]
        }
        log.info("invoking whisper-cli \(args.joined(separator: " "), privacy: .public)")

        let result = try await run(executable: settings.whisperCliPath, arguments: args)
        if result.terminationStatus != 0 {
            throw TranscriberError.nonZeroExit(result.terminationStatus, result.stderr)
        }

        guard let raw = try? String(contentsOf: txtURL, encoding: .utf8) else {
            // Name the user's file, not the cache copy whisper actually read.
            throw TranscriberError.noOutput(
                stderr: result.stderr.replacingOccurrences(of: input.path, with: wav.lastPathComponent))
        }
        let withRules = Self.applyDictionaryRules(to: raw, rules: rules)
        let text = Self.layOut(withRules, as: layout)
        return Self.isAnnotationOnly(text) ? "" : text
    }

    /// `.singleLine` suits pasting a dictation; `.lines` keeps whisper's segment breaks for long files.
    enum Layout {
        case singleLine
        case lines
    }

    static func layOut(_ text: String, as layout: Layout) -> String {
        switch layout {
        case .singleLine:
            return text
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        case .lines:
            return text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
    }

    /// Whisper's text context is 448 tokens and it keeps at most half for the prompt; 600 chars stays under that.
    static let promptCharacterBudget = 600

    /// The dictionary's correct spellings as a whisper initial prompt: trimmed, non-empty,
    /// de-duplicated in original order, comma-joined, cut before the term that would pass the budget.
    static func vocabularyPrompt(from rules: [DictionaryRule], budget: Int = promptCharacterBudget) -> String {
        var seen = Set<String>()
        var out = ""
        for rule in rules {
            let term = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, seen.insert(term).inserted else { continue }
            let next = out.isEmpty ? term : out + ", " + term
            if next.count > budget { break }
            out = next
        }
        return out
    }

    /// True when the whole transcript is one non-speech annotation, e.g. `[BLANK_AUDIO]`, `(silence)`, `*cisza*`.
    static func isAnnotationOnly(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: #"^(\[[^\[\]]*\]|\([^()]*\)|\*[^*]*\*)$"#, options: .regularExpression) != nil
    }

    static let maxThreads = 8

    /// Thread count for whisper-cli: performance cores when known, else all active cores, capped at `maxThreads`.
    static func threadCount(performanceCores: Int?, activeProcessors: Int) -> Int {
        max(1, min(maxThreads, performanceCores ?? activeProcessors))
    }

    private static func performanceCoreCount() -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0, value > 0 else { return nil }
        return Int(value)
    }

    /// Case-insensitive whole-word rule application. Matches the trigger as a
    /// word (bounded by non-word chars or string ends) and substitutes the
    /// replacement verbatim, so rule case is preserved.
    static func applyDictionaryRules(to text: String, rules: [DictionaryRule]) -> String {
        guard !rules.isEmpty else { return text }
        var out = text
        for rule in rules {
            let trimmed = rule.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            // Word-boundary regex: \b sits between word and non-word chars,
            // which works for ASCII triggers; for Unicode triggers we fall
            // back to lookarounds excluding letters/digits.
            let pattern = "(?<![\\p{L}\\p{N}_])\(escaped)(?![\\p{L}\\p{N}_])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(
                in: out, options: [], range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: rule.replacement)
            )
        }
        return out
    }

    private struct ProcessResult {
        let terminationStatus: Int32
        let stderr: String
    }

    /// Cancelling the calling task terminates the subprocess and throws `CancellationError`.
    private func run(executable: String, arguments: [String]) async throws -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments

        // terminationHandler stays the only place that resumes; cancel just kills.
        let kill: @Sendable () -> Void = {
            guard proc.isRunning else { return }
            proc.terminate()
        }

        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ProcessResult, Error>) in
                let errPipe = Pipe()
                // stdout echoes the transcript; an undrained Pipe would block on a long one.
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = errPipe

                proc.terminationHandler = { p in
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    cont.resume(returning: ProcessResult(
                        terminationStatus: p.terminationStatus,
                        stderr: String(data: errData, encoding: .utf8) ?? ""
                    ))
                }

                do {
                    try proc.run()
                } catch {
                    cont.resume(throwing: error)
                    return
                }
                // A cancel that arrived before launch found nothing to kill.
                if Task.isCancelled { kill() }
            }
        } onCancel: {
            kill()
        }
        // A killed run exits with SIGTERM; report it as the cancel it was.
        try Task.checkCancellation()
        return result
    }
}
