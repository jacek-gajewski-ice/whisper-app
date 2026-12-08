import Testing
import Foundation
@testable import WhisperDictate

/// Stand-in whisper-cli: runs `body` with `$of` set to the `-of` prefix.
private struct LayoutWhisper {
    let dir: URL
    let script: URL
    let model: URL
    let wav: URL

    init(body: String) throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriberLayoutTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        script = dir.appendingPathComponent("whisper-cli")
        model = dir.appendingPathComponent("model.bin")
        wav = dir.appendingPathComponent("talk.wav")
        try """
        #!/bin/sh
        echo $$ > '\(dir.path)/pid'
        while [ $# -gt 0 ]; do case "$1" in -of) of="$2"; shift;; esac; shift; done
        \(body)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try Data().write(to: model)
        try Data().write(to: wav)
    }

    var settings: TranscriberSettings {
        TranscriberSettings(whisperCliPath: script.path, modelPath: model.path, language: "en")
    }

    var started: Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent("pid").path) }
}

private let segments = #"printf ' First segment.  \n\n   Second  one. \n' > "$of.txt""#

@Suite struct TranscriberLayoutTests {
    @Test func single_line_collapses_all_whitespace() {
        #expect(Transcriber.layOut(" a  b\n\n c \n", as: .singleLine) == "a b c")
    }

    @Test func lines_trims_each_line_and_drops_empty_ones() {
        #expect(Transcriber.layOut(" First segment.  \n\n   Second  one. \n \t\n", as: .lines)
            == "First segment.\nSecond  one.")
    }

    @Test func transcribe_defaults_to_one_line() async throws {
        let fake = try LayoutWhisper(body: segments)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let text = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings)
        #expect(text == "First segment. Second one.")
    }

    @Test func transcribe_keeps_segment_lines_when_asked() async throws {
        let fake = try LayoutWhisper(body: segments)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let text = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings, layout: .lines)
        #expect(text == "First segment.\nSecond  one.")
    }

    @Test func lines_layout_still_drops_annotation_only_output() async throws {
        let fake = try LayoutWhisper(body: #"printf '\n [BLANK_AUDIO] \n\n' > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let text = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings, layout: .lines)
        #expect(text == "")
    }
}

@MainActor
@Suite struct FileTranscriptionTests {
    private func waitUntil(_ condition: () -> Bool) async throws {
        let started = Date()
        while !condition(), Date().timeIntervalSince(started) < 5 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @Test func start_without_a_file_does_nothing() {
        let job = FileTranscription()
        job.start()
        #expect(job.phase == .idle)
    }

    @Test func a_finished_job_keeps_line_breaks() async throws {
        let fake = try LayoutWhisper(body: segments)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let job = FileTranscription(makeSettings: { fake.settings })
        job.select(fake.wav)
        job.start()
        #expect(job.phase == .running)
        try await waitUntil { job.phase != .running }
        #expect(job.phase == .finished("First segment.\nSecond  one."))
        #expect(job.file == fake.wav)
    }

    @Test func a_failure_shows_its_message() async throws {
        let fake = try LayoutWhisper(body: "exit 3")
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let job = FileTranscription(makeSettings: { fake.settings })
        job.select(fake.wav)
        job.start()
        try await waitUntil { job.phase != .running }
        guard case .failed(let message) = job.phase else {
            Issue.record("expected failure, got \(job.phase)")
            return
        }
        #expect(message.contains("exited 3"))
    }

    @Test func cancel_returns_to_idle_with_the_file_kept() async throws {
        let fake = try LayoutWhisper(body: "exec sleep 30")
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let job = FileTranscription(makeSettings: { fake.settings })
        job.select(fake.wav)
        job.start()
        try await waitUntil { fake.started }
        job.cancel()
        #expect(job.phase == .idle)
        #expect(job.file == fake.wav)
        // The cancelled task's late completion must not overwrite the idle state.
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(job.phase == .idle)
    }

    @Test func start_while_running_does_not_start_a_second_job() async throws {
        let fake = try LayoutWhisper(body: "exec sleep 30")
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        var calls = 0
        let job = FileTranscription(makeSettings: { calls += 1; return fake.settings })
        job.select(fake.wav)
        job.start()
        job.start()
        #expect(calls == 1)
        job.clear()
        #expect(job.phase == .idle)
        #expect(job.file == nil)
    }
}
