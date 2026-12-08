import Testing
import Foundation
@testable import WhisperDictate

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("TranscriberFileInputTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// 0.25 s of a 440 Hz tone as 22.05 kHz stereo 16-bit PCM, so conversion has to resample and downmix.
/// `amplitudes` gives the tone's peak per channel (left, right).
private func writeToneWav(to url: URL, amplitudes: [Double] = [8_000, 8_000]) throws {
    let rate = 22_050, channels = amplitudes.count, frames = rate / 4
    var samples = Data()
    for i in 0..<frames {
        let s = sin(Double(i) * 2 * .pi * 440 / Double(rate))
        for a in amplitudes { withUnsafeBytes(of: Int16(s * a).littleEndian) { samples.append(contentsOf: $0) } }
    }
    var d = Data("RIFF".utf8)
    func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
    u32(36 + samples.count)
    d.append(contentsOf: Data("WAVEfmt ".utf8))
    u32(16); u16(1); u16(channels); u32(rate); u32(rate * channels * 2); u16(channels * 2); u16(16)
    d.append(contentsOf: Data("data".utf8))
    u32(samples.count)
    d.append(samples)
    try d.write(to: url)
}

private func afconvert(_ args: [String]) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
    p.arguments = args
    try p.run()
    p.waitUntilExit()
    #expect(p.terminationStatus == 0)
}

/// Body of the first RIFF/WAVE chunk named `name`.
private func wavChunk(_ name: String, in url: URL) throws -> Data? {
    let d = try Data(contentsOf: url)
    guard d.count >= 36, d.prefix(4) == Data("RIFF".utf8), d[8..<12] == Data("WAVE".utf8) else { return nil }
    // Walk chunks: afconvert puts a FLLR padding chunk between fmt and data.
    var off = 12
    while off + 8 <= d.count {
        let id = String(decoding: d[off..<off + 4], as: UTF8.self)
        let size = Int(d[off + 4..<off + 8].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        if id == name { return Data(d[(off + 8)..<min(off + 8 + size, d.count)]) }
        off += 8 + size + (size & 1)
    }
    return nil
}

/// Format fields of a WAV file's fmt chunk.
private func wavFormat(_ url: URL) throws -> (format: UInt16, channels: UInt16, rate: UInt32, bits: UInt16)? {
    guard let f = try wavChunk("fmt ", in: url) else { return nil }
    func u16(_ o: Int) -> UInt16 { f.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt16.self) } }
    func u32(_ o: Int) -> UInt32 { f.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } }
    return (u16(0), u16(2), u32(4), u16(14))
}

@Suite struct TranscriberFileInputTests {
    @Test func only_formats_whisper_cannot_read_need_conversion() {
        for name in ["a.wav", "a.WAV", "a.mp3", "a.MP3", "a.flac", "a.Flac"] {
            #expect(!Transcriber.needsConversion(URL(fileURLWithPath: name)), "\(name)")
        }
        for name in ["a.m4a", "a.M4A", "a.mp4", "a.mov", "a.MOV", "a.aiff"] {
            #expect(Transcriber.needsConversion(URL(fileURLWithPath: name)), "\(name)")
        }
    }

    @Test func supported_list_is_case_insensitive_and_excludes_webm() {
        #expect(Transcriber.isSupported(URL(fileURLWithPath: "/x/Talk.MP3")))
        #expect(Transcriber.isSupported(URL(fileURLWithPath: "/x/clip.mov")))
        #expect(!Transcriber.isSupported(URL(fileURLWithPath: "/x/clip.webm")))
        #expect(!Transcriber.isSupported(URL(fileURLWithPath: "/x/notes.txt")))
        #expect(!Transcriber.supportedExtensions.contains("webm"))
    }

    @Test func conversion_turns_m4a_into_16k_mono_16bit_wav() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("tone.wav")
        let m4a = dir.appendingPathComponent("tone.m4a")
        let out = dir.appendingPathComponent("out.wav")
        try writeToneWav(to: src)
        try afconvert(["-f", "m4af", "-d", "aac", src.path, m4a.path])

        try await Transcriber().convertToWav(m4a, to: out)

        let fmt = try #require(try wavFormat(out))
        #expect(fmt.format == 1)
        #expect(fmt.channels == 1)
        #expect(fmt.rate == 16_000)
        #expect(fmt.bits == 16)
    }

    @Test func conversion_mixes_stereo_aiff_instead_of_dropping_the_right_channel() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("right.wav")
        let aiff = dir.appendingPathComponent("right.aiff")
        let out = dir.appendingPathComponent("out.wav")
        try writeToneWav(to: src, amplitudes: [0, 12_000])
        try afconvert(["-f", "AIFF", "-d", "BEI16", src.path, aiff.path])

        try await Transcriber().convertToWav(aiff, to: out)

        let fmt = try #require(try wavFormat(out))
        #expect(fmt.channels == 1)
        let pcm = try #require(try wavChunk("data", in: out))
        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(!samples.isEmpty)
        let rms = (samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
        #expect(rms > 1_000, "rms \(rms)")
    }

    @Test func conversion_of_a_nonsense_file_throws_a_clear_error() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let junk = dir.appendingPathComponent("junk.m4a")
        try Data("not audio".utf8).write(to: junk)
        do {
            try await Transcriber().convertToWav(junk, to: dir.appendingPathComponent("out.wav"))
            Issue.record("expected throw")
        } catch let e as TranscriberError {
            guard case .conversionFailed = e else { Issue.record("unexpected: \(e)"); return }
            let msg = e.localizedDescription
            #expect(msg.contains("junk.m4a"))
            #expect(msg.contains("Couldn't open input file"))
        }
    }
}

/// Stand-in whisper-cli that records the -f / -of it was given.
private struct RecordingWhisper {
    let dir: URL
    let script: URL
    let model: URL

    init(body: String) throws {
        dir = try makeTempDir()
        script = dir.appendingPathComponent("whisper-cli")
        model = dir.appendingPathComponent("model.bin")
        try """
        #!/bin/sh
        while [ $# -gt 0 ]; do case "$1" in -of) of="$2"; shift;; -f) f="$2"; shift;; esac; shift; done
        echo "$f" > '\(dir.path)/input'
        echo "$of" > '\(dir.path)/prefix'
        test -f "$f" && echo present > '\(dir.path)/input-existed'
        \(body)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try Data().write(to: model)
    }

    var settings: TranscriberSettings {
        TranscriberSettings(whisperCliPath: script.path, modelPath: model.path, language: "en")
    }

    func recorded(_ name: String) -> String? {
        (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@Suite struct TranscriberFileRunTests {
    @Test func m4a_input_is_converted_in_the_cache_and_cleaned_up() async throws {
        let fake = try RecordingWhisper(body: #"echo hello there > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let src = fake.dir.appendingPathComponent("tone.wav")
        // Named like the dictation file so a clash with recording.wav/.txt would show.
        let m4a = fake.dir.appendingPathComponent("recording.m4a")
        try writeToneWav(to: src)
        try afconvert(["-f", "m4af", "-d", "aac", src.path, m4a.path])

        let text = try await Transcriber().transcribe(wav: m4a, settings: fake.settings)

        #expect(text == "hello there")
        let input = try #require(fake.recorded("input"))
        let prefix = try #require(fake.recorded("prefix"))
        #expect(fake.recorded("input-existed") == "present")
        #expect(input.hasSuffix(".wav"))
        #expect(input != m4a.path)
        #expect(!input.hasSuffix("/recording.wav"))
        #expect(!prefix.hasSuffix("/recording"))
        #expect(!FileManager.default.fileExists(atPath: input))
        #expect(!FileManager.default.fileExists(atPath: prefix + ".txt"))
    }

    @Test func readable_input_is_passed_through_without_conversion() async throws {
        let fake = try RecordingWhisper(body: #"echo ok > "$of.txt""#)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let mp3 = fake.dir.appendingPathComponent("recording.MP3")
        try Data().write(to: mp3)

        let text = try await Transcriber().transcribe(wav: mp3, settings: fake.settings)

        #expect(text == "ok")
        #expect(fake.recorded("input") == mp3.path)
        let prefix = try #require(fake.recorded("prefix"))
        #expect(!prefix.hasSuffix("/recording"))
        #expect(!FileManager.default.fileExists(atPath: prefix + ".txt"))
    }

    @Test func clean_exit_without_output_reports_whispers_error_line() async throws {
        let fake = try RecordingWhisper(body: """
        echo "load_backend: loaded CPU backend from /somewhere/libggml-cpu.so" >&2
        echo "read_audio_data: failed to read audio data" >&2
        echo "error: failed to read audio file '$f'" >&2
        exit 0
        """)
        defer { try? FileManager.default.removeItem(at: fake.dir) }
        let mp3 = fake.dir.appendingPathComponent("clip.mp3")
        try Data().write(to: mp3)
        do {
            _ = try await Transcriber().transcribe(wav: mp3, settings: fake.settings)
            Issue.record("expected throw")
        } catch let e as TranscriberError {
            guard case .noOutput = e else { Issue.record("unexpected: \(e)"); return }
            let msg = e.localizedDescription
            #expect(msg.contains("failed to read audio file 'clip.mp3'"))
            #expect(!msg.contains("load_backend"))
            #expect(!msg.contains(fake.dir.path))
        }
    }
}

@Suite struct LanguageChoiceTests {
    @Test func the_table_holds_all_100_whisper_codes_alphabetically() {
        let codes = Defaults.whisperLanguages.map(\.code)
        #expect(codes.count == 100)
        #expect(Set(codes).count == 100)
        let names = Defaults.whisperLanguages.map(\.label)
        #expect(names == names.sorted())
        #expect(codes.contains("jw") && codes.contains("yue") && !codes.contains("jv"))
    }

    @Test func order_is_auto_then_preferred_then_the_rest_alphabetically() {
        let choices = Defaults.languageChoices(preferred: ["de-DE", "pl-PL", "de-AT"])
        #expect(choices.prefix(3).map(\.code) == ["auto", "de", "pl"])
        #expect(choices.count == 101)
        #expect(Set(choices.map(\.code)).count == choices.count)
        let rest = choices.dropFirst(3).map(\.label)
        #expect(rest == rest.sorted())
    }

    @Test func locale_codes_map_to_whisper_spellings_and_unsupported_ones_are_skipped() {
        #expect(Defaults.whisperCodes(forPreferred: ["nb-NO", "jv", "fil-PH", "zh-Hans-CN", "chr", "pl"])
                == ["no", "jw", "tl", "zh", "pl"])
    }

    @Test func an_unlisted_stored_code_is_appended_so_pickers_show_it() {
        #expect(Defaults.languageChoices(including: "en", preferred: []).count == 101)
        let withXx = Defaults.languageChoices(including: "xx", preferred: [])
        #expect(withXx.count == 102)
        #expect(withXx.last?.code == "xx")
        #expect(withXx.last?.label == "XX")
    }

    @Test func default_is_the_first_supported_preferred_language_else_auto() {
        #expect(Defaults.defaultLanguage(preferred: ["chr-US", "fr-CA", "en-US"]) == "fr")
        #expect(Defaults.defaultLanguage(preferred: ["chr-US"]) == "auto")
        #expect(Defaults.defaultLanguage(preferred: []) == "auto")
    }

    @Test func launch_stores_pl_for_existing_installs_and_the_locale_default_for_new_ones() {
        #expect(Defaults.languageToStoreAtLaunch(stored: nil, historyExists: true, preferred: ["en-US"]) == "pl")
        #expect(Defaults.languageToStoreAtLaunch(stored: nil, historyExists: false, preferred: ["en-US"]) == "en")
        #expect(Defaults.languageToStoreAtLaunch(stored: nil, historyExists: false, preferred: []) == "auto")
        #expect(Defaults.languageToStoreAtLaunch(stored: "de", historyExists: true, preferred: ["en-US"]) == nil)
    }
}
