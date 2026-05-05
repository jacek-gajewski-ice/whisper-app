import Foundation
import SwiftUI
import AVFoundation
import AppKit

@MainActor
final class DictationController: ObservableObject {
    enum State: Equatable {
        case idle
        case recording
        case transcribing
        case error(String)

        var menuBarSymbol: String {
            switch self {
            case .idle: return "mic"
            case .recording: return "mic.fill"
            case .transcribing: return "waveform"
            case .error: return "exclamationmark.triangle"
            }
        }

        var description: String {
            switch self {
            case .idle: return "Idle"
            case .recording: return "Recording…"
            case .transcribing: return "Transcribing…"
            case .error(let msg): return "Error: \(msg)"
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastTranscript: String = ""

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let paster = Paster()
    private let pttMonitor = PushToTalkMonitor()
    private var shortcuts: ShortcutManager?
    private let log = Log.category("Controller")
    let history = HistoryStore()
    private var recordingStart: Date?

    private var recordingURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recording.wav")
    }

    init() {
        pttMonitor.onPress = { [weak self] in self?.handlePttPress() }
        pttMonitor.onRelease = { [weak self] in self?.handlePttRelease() }
        pttMonitor.start()
        let mgr = ShortcutManager(controller: self)
        mgr.start()
        shortcuts = mgr
    }

    func toggle() {
        switch state {
        case .idle, .error:
            startRecording()
        case .recording:
            stopAndTranscribe()
        case .transcribing:
            log.info("toggle ignored while transcribing")
        }
    }

    private func handlePttPress() {
        switch state {
        case .idle, .error:
            startRecording()
        case .recording, .transcribing:
            log.info("PTT press ignored in state \(self.state.description, privacy: .public)")
        }
    }

    private func handlePttRelease() {
        if case .recording = state {
            stopAndTranscribe()
        }
    }

    private func startRecording() {
        // AVAudioEngine doesn't reliably trigger the TCC mic prompt for ad-hoc-
        // signed apps; AVCaptureDevice.requestAccess does. Resume on main.
        ensureMicrophoneAccess { [weak self] granted in
            guard let self else { return }
            guard granted else {
                let msg = "Microphone access denied. Grant it in System Settings → Privacy & Security → Microphone, then try again."
                self.log.error("\(msg, privacy: .public)")
                self.state = .error(msg)
                self.notify(title: "Microphone blocked", body: msg)
                return
            }
            self.beginCapture()
        }
    }

    private func beginCapture() {
        let url = recordingURL
        do {
            let uid = Defaults.audioInputDevice
            try recorder.start(writingTo: url, deviceUID: uid.isEmpty ? nil : uid)
            recordingStart = Date()
            state = .recording
            log.info("recording -> \(url.path, privacy: .public)")
            playSound(named: "Tink")
            performHaptic()
        } catch {
            let ns = error as NSError
            let detail = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
            log.error("recorder.start failed: \(detail, privacy: .public)")
            state = .error(detail)
            notify(title: "Recording failed", body: detail)
        }
    }

    private func ensureMicrophoneAccess(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            Permissions.requestMicrophone(completion)
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }

    private func stopAndTranscribe() {
        recorder.stop()
        state = .transcribing
        playSound(named: "Pop")
        performHaptic()
        let url = recordingURL
        let started = recordingStart
        recordingStart = nil
        let stopped = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                let text = try await self.transcriber.transcribe(wav: url, settings: .fromDefaults())
                await MainActor.run {
                    self.lastTranscript = text
                    self.state = .idle
                    self.log.info("transcribed (\(text.count) chars)")
                    if !text.isEmpty {
                        self.recordHistory(text: text, start: started, stop: stopped)
                    }
                    self.handleResult(text)
                }
            } catch {
                await MainActor.run {
                    self.log.error("transcribe failed: \(error.localizedDescription, privacy: .public)")
                    self.state = .error(error.localizedDescription)
                    self.notify(title: "Transcription failed", body: error.localizedDescription)
                }
            }
        }
    }

    /// Hard-cancel an in-flight recording without producing a transcript or history row.
    /// Bound to Esc by `ShortcutManager`.
    func cancel() {
        guard case .recording = state else { return }
        recorder.stop()
        try? FileManager.default.removeItem(at: recordingURL)
        recordingStart = nil
        state = .idle
        log.info("recording cancelled")
        playSound(named: "Funk")
    }

    /// Re-paste the last successful transcript. Routes through the same paster
    /// the post-dictation handler uses, so auto-paste / clipboard-only behave
    /// identically. Bound to ⌃⌥V by `ShortcutManager`.
    func repasteLast() {
        guard !lastTranscript.isEmpty else {
            log.info("repaste: nothing to paste")
            return
        }
        handleResult(lastTranscript)
    }

    private func recordHistory(text: String, start: Date?, stop: Date) {
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        let duration = start.map { stop.timeIntervalSince($0) } ?? 0
        let modelName = URL(fileURLWithPath: Defaults.modelPath).lastPathComponent
        let record = HistoryRecord(
            timestamp: start ?? stop,
            text: text,
            words: words,
            durationSec: max(0, duration),
            modelName: modelName,
            language: Defaults.language
        )
        history.append(record)
    }

    private func handleResult(_ text: String) {
        guard !text.isEmpty else {
            log.info("empty transcript, nothing to paste")
            return
        }
        if Defaults.autoPaste {
            paster.pasteText(text) { [weak self] err in
                guard let self else { return }
                if let err {
                    self.log.error("paste failed: \(err.localizedDescription)")
                    self.notify(title: "Clipboard updated",
                                body: "Paste manually (⌘V). Reason: \(err.localizedDescription)")
                }
            }
        } else {
            paster.copyOnly(text)
        }
    }

    private func playSound(named name: String) {
        guard Defaults.playSounds else { return }
        NSSound(named: name)?.play()
    }

    private func performHaptic() {
        guard Defaults.hapticFeedback else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Replaces deprecated NSUserNotification: log + Basso beep is enough
    /// signal without pulling in UserNotifications auth-prompt plumbing.
    private func notify(title: String, body: String) {
        log.error("\(title): \(body)")
        NSSound(named: "Basso")?.play()
    }
}
