import Foundation
import OSLog

struct TranscriberSettings {
    var whisperCliPath: String
    var modelPath: String
    var language: String   // ISO code, or "auto" for whisper's auto-detect

    static func fromDefaults() -> TranscriberSettings {
        TranscriberSettings(
            whisperCliPath: Defaults.whisperCliPath,
            modelPath: Defaults.modelPath,
            language: Defaults.language
        )
    }
}

enum TranscriberError: LocalizedError {
    case binaryMissing(String)
    case modelMissing(String)
    case wavMissing(String)
    case nonZeroExit(Int32, String)
    case noOutput(String)

    var errorDescription: String? {
        switch self {
        case .binaryMissing(let p): return "whisper-cli not found at \(p)"
        case .modelMissing(let p): return "Model not found at \(p)"
        case .wavMissing(let p): return "Recording missing at \(p)"
        case .nonZeroExit(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "whisper-cli exited \(code): \(trimmed)"
        case .noOutput(let p): return "No transcript produced at \(p)"
        }
    }
}

final class Transcriber {
    private let log = Log.category("Transcribe")

    func transcribe(wav: URL, settings: TranscriberSettings) async throws -> String {
        guard FileManager.default.fileExists(atPath: settings.whisperCliPath) else {
            throw TranscriberError.binaryMissing(settings.whisperCliPath)
        }
        guard FileManager.default.fileExists(atPath: settings.modelPath) else {
            throw TranscriberError.modelMissing(settings.modelPath)
        }
        guard FileManager.default.fileExists(atPath: wav.path) else {
            throw TranscriberError.wavMissing(wav.path)
        }

        // whisper-cli writes <out_prefix>.txt; pass the wav path without the .wav extension.
        let outPrefix = wav.deletingPathExtension().path
        var args: [String] = [
            "-m", settings.modelPath,
            "-t", "8",
            "-nt", "-np",
            "-otxt", "-of", outPrefix,
            "-f", wav.path
        ]
        // Always pass -l: whisper-cli defaults to "en", which force-translates
        // non-English speech instead of detecting it. "auto" is its detect keyword.
        args.insert(contentsOf: ["-l", settings.language], at: 0)
        log.info("invoking whisper-cli \(args.joined(separator: " "))")

        let result = try await run(executable: settings.whisperCliPath, arguments: args)
        if result.terminationStatus != 0 {
            throw TranscriberError.nonZeroExit(result.terminationStatus, result.stderr)
        }

        let txtURL = URL(fileURLWithPath: outPrefix + ".txt")
        guard let raw = try? String(contentsOf: txtURL, encoding: .utf8) else {
            throw TranscriberError.noOutput(txtURL.path)
        }
        let withRules = Self.applyDictionaryRules(to: raw, rules: Defaults.loadDictionaryRules() ?? [])
        return withRules
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Case-insensitive whole-word rule application. Matches the trigger as a
    /// word (bounded by non-word chars or string ends) and substitutes the
    /// replacement verbatim, so rule case is preserved.
    static func applyDictionaryRules(to text: String, rules: [MockDictRule]) -> String {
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

    private func run(executable: String, arguments: [String]) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ProcessResult, Error>) in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments

            let errPipe = Pipe()
            proc.standardOutput = Pipe()  // discard stdout (suppressed via -nt -np)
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
            }
        }
    }
}
