import Testing
import Foundation
@testable import WhisperDictate

/// Drives `Transcriber` with a shell script standing in for whisper-cli.
private struct FakeWhisper {
    let dir: URL
    let script: URL
    let model: URL
    let wav: URL
    let pidFile: URL

    /// `body` runs after the script records its PID; `exec` keeps the PID the one Process kills.
    init(body: String) throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriberTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        script = dir.appendingPathComponent("whisper-cli")
        model = dir.appendingPathComponent("model.bin")
        wav = dir.appendingPathComponent("rec-\(UUID().uuidString).wav")
        pidFile = dir.appendingPathComponent("pid")
        try "#!/bin/sh\necho $$ > '\(pidFile.path)'\n\(body)\n"
            .write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try Data().write(to: model)
        try Data().write(to: wav)
    }

    var settings: TranscriberSettings {
        TranscriberSettings(whisperCliPath: script.path, modelPath: model.path, language: "en")
    }

    var pid: pid_t? {
        (try? String(contentsOf: pidFile, encoding: .utf8))
            .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: dir)
        let txt = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
            .appendingPathComponent(wav.deletingPathExtension().lastPathComponent + ".txt")
        try? FileManager.default.removeItem(at: txt)
    }
}

@Suite struct TranscriberCancellationTests {
    @Test func cancelling_the_task_kills_whisper_and_throws_cancellation() async throws {
        let fake = try FakeWhisper(body: "exec sleep 30")
        defer { fake.cleanUp() }
        let started = Date()
        let task = Task { try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings) }
        // Wait for the script to start so the cancel hits a running process.
        while fake.pid == nil, Date().timeIntervalSince(started) < 5 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("expected throw")
        } catch is CancellationError {
        } catch { Issue.record("unexpected: \(error)") }
        #expect(Date().timeIntervalSince(started) < 10)
        let pid = try #require(fake.pid)
        #expect(kill(pid, 0) == -1 && errno == ESRCH)
    }

    @Test func cancel_before_launch_still_throws_cancellation() async throws {
        let fake = try FakeWhisper(body: "exec sleep 30")
        defer { fake.cleanUp() }
        let started = Date()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings)
        }
        do {
            _ = try await task.value
            Issue.record("expected throw")
        } catch is CancellationError {
        } catch { Issue.record("unexpected: \(error)") }
        #expect(Date().timeIntervalSince(started) < 10)
        if let pid = fake.pid {
            #expect(kill(pid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test func non_zero_exit_still_reports_exit_code_and_stderr() async throws {
        let fake = try FakeWhisper(body: "echo boom >&2\nexit 3")
        defer { fake.cleanUp() }
        do {
            _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings)
            Issue.record("expected throw")
        } catch let TranscriberError.nonZeroExit(code, stderr) {
            #expect(code == 3)
            #expect(stderr.contains("boom"))
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func clean_exit_without_output_still_reports_noOutput() async throws {
        let fake = try FakeWhisper(body: "exit 0")
        defer { fake.cleanUp() }
        do {
            _ = try await Transcriber().transcribe(wav: fake.wav, settings: fake.settings)
            Issue.record("expected throw")
        } catch TranscriberError.noOutput {
        } catch { Issue.record("unexpected: \(error)") }
    }
}
