import Testing
import Foundation
@testable import WhisperDictate

private func rule(_ replacement: String) -> DictionaryRule {
    DictionaryRule(trigger: "x", replacement: replacement)
}

@Suite struct TranscriberVocabularyPromptTests {
    @Test func joins_replacements_in_order_without_blanks_or_duplicates() {
        let rules = ["Kubernetes", "  ", "Jacek", "Kubernetes", " WhisperDictate "].map(rule)
        #expect(Transcriber.vocabularyPrompt(from: rules) == "Kubernetes, Jacek, WhisperDictate")
    }

    @Test func no_rules_give_an_empty_prompt() {
        #expect(Transcriber.vocabularyPrompt(from: []) == "")
        #expect(Transcriber.vocabularyPrompt(from: [rule(""), rule(" \n")]) == "")
    }

    @Test func budget_cuts_between_terms_never_inside_one() {
        let rules = ["abc", "defg", "hij"].map(rule)
        // "abc, defg" is exactly 9 characters.
        #expect(Transcriber.vocabularyPrompt(from: rules, budget: 9) == "abc, defg")
        #expect(Transcriber.vocabularyPrompt(from: rules, budget: 8) == "abc")
        #expect(Transcriber.vocabularyPrompt(from: rules, budget: 2) == "")
    }

    @Test func default_budget_holds_the_prompt_under_600_characters() {
        let rules = (0..<200).map { rule("Term\($0)") }
        let prompt = Transcriber.vocabularyPrompt(from: rules)
        #expect(Transcriber.promptCharacterBudget == 600)
        #expect(prompt.count <= 600)
        #expect(prompt.hasPrefix("Term0, Term1"))
        #expect(prompt.split(separator: ",").allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("Term") })
    }
}

@Suite struct TranscriberAnnotationTests {
    @Test func a_single_annotation_is_recognised() {
        for text in ["[BLANK_AUDIO]", "(silence)", "[Muzyka]", "*cisza*", "  [ Music ]  ", "()"] {
            #expect(Transcriber.isAnnotationOnly(text), "\(text)")
        }
    }

    @Test func transcripts_with_speech_or_several_annotations_are_kept() {
        for text in ["", "Hello [laughs] world", "[a] and [b]", "(a) x (b)", "*a* b *c*",
                     "[BLANK_AUDIO] [BLANK_AUDIO]", "Hello.", "[note] trailing", "leading (aside)"] {
            #expect(!Transcriber.isAnnotationOnly(text), "\(text)")
        }
    }
}

@Suite struct TranscriberThreadCountTests {
    @Test func performance_cores_are_used_up_to_eight() {
        #expect(Transcriber.threadCount(performanceCores: 4, activeProcessors: 12) == 4)
        #expect(Transcriber.threadCount(performanceCores: 10, activeProcessors: 14) == 8)
    }

    @Test func active_processors_are_the_fallback_and_one_is_the_floor() {
        #expect(Transcriber.threadCount(performanceCores: nil, activeProcessors: 6) == 6)
        #expect(Transcriber.threadCount(performanceCores: nil, activeProcessors: 16) == 8)
        #expect(Transcriber.threadCount(performanceCores: nil, activeProcessors: 0) == 1)
        #expect(Transcriber.threadCount(performanceCores: 0, activeProcessors: 0) == 1)
    }
}

/// Stand-in whisper-cli that saves its arguments, one per line, then runs `body`.
private struct ArgsWhisper {
    let dir: URL
    let script: URL
    let model: URL
    let wav: URL

    init(body: String) throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriberQualityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        script = dir.appendingPathComponent("whisper-cli")
        model = dir.appendingPathComponent("model.bin")
        wav = dir.appendingPathComponent("clip.wav")
        try """
        #!/bin/sh
        printf '%s\\n' "$@" > '\(dir.path)/args'
        while [ $# -gt 0 ]; do case "$1" in -of) of="$2"; shift;; esac; shift; done
        \(body)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try Data().write(to: model)
        try Data().write(to: wav)
    }

    func settings(vad: String? = nil) -> TranscriberSettings {
        TranscriberSettings(whisperCliPath: script.path, modelPath: model.path, language: "en", vadModelPath: vad)
    }

    var args: [String] {
        ((try? String(contentsOf: dir.appendingPathComponent("args"), encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }
}

@Suite struct TranscriberQualityRunTests {
    @Test func vad_flags_are_passed_only_with_a_vad_model() async throws {
        let fake = try ArgsWhisper(body: #"echo hi > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }

        _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings())
        #expect(!fake.args.contains("--vad"))
        #expect(!fake.args.contains("-vm"))

        _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings(vad: "/m/ggml-silero-v5.1.2.bin"))
        let args = fake.args
        let vm = try #require(args.firstIndex(of: "-vm"))
        #expect(args.contains("--vad"))
        #expect(args[vm + 1] == "/m/ggml-silero-v5.1.2.bin")
    }

    @Test func thread_flag_is_between_one_and_eight() async throws {
        let fake = try ArgsWhisper(body: #"echo hi > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings())
        let args = fake.args
        let t = try #require(args.firstIndex(of: "-t"))
        let n = try #require(Int(args[t + 1]))
        #expect((1...8).contains(n))
    }

    @Test func empty_output_file_means_no_speech_and_returns_empty() async throws {
        // What whisper-cli 1.9.4 does with --vad when it finds no speech.
        let fake = try ArgsWhisper(body: #": > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let text = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings(vad: "/m/ggml-silero-v5.1.2.bin"))
        #expect(text == "")
    }

    @Test func missing_output_file_with_vad_is_still_noOutput() async throws {
        let fake = try ArgsWhisper(body: "echo \"error: failed to read audio file\" >&2\nexit 0")
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        do {
            _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings(vad: "/m/ggml-silero-v5.1.2.bin"))
            Issue.record("expected throw")
        } catch TranscriberError.noOutput {
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func annotation_only_output_returns_empty() async throws {
        let fake = try ArgsWhisper(body: #"echo " [BLANK_AUDIO]" > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let text = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings())
        #expect(text == "")
    }
}
