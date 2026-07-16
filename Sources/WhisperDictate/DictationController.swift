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

    enum TriggerKind {
        case longHold
        case quickTap
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastTranscript: String = ""
    @Published private(set) var lastRawTranscript: String = ""
    @Published private(set) var audioLevel: Float = 0

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let paster = Paster()
    private let pttMonitor = PushToTalkMonitor()
    private var shortcuts: ShortcutManager?
    private var floatingHUD: FloatingHUDWindowController?
    private let log = Log.category("Controller")
    let history = HistoryStore()
    private var recordingStart: Date?
    private var levelTimer: DispatchSourceTimer?

    /// Owned externally and injected by `WhisperDictateApp`. Optional so
    /// existing call sites that construct a controller without enhancement
    /// keep compiling.
    var enhancementService: EnhancementService?
    var promptStore: PromptStore?

    private var enhancementTask: Task<Void, Never>?

    private var recordingURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recording.wav")
    }

    init() {
        pttMonitor.onLongHold = { [weak self] in self?.handlePttTrigger(.longHold) }
        pttMonitor.onQuickTap = { [weak self] in self?.handlePttTrigger(.quickTap) }
        pttMonitor.start()
        let mgr = ShortcutManager(controller: self)
        mgr.start()
        shortcuts = mgr
        floatingHUD = FloatingHUDWindowController(controller: self)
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

    /// Routes both push-to-talk gestures through one place so the trigger
    /// table stays auditable. Long-hold from idle starts recording; either
    /// gesture from .recording stops & transcribes; a quick-tap from idle
    /// is intentionally ignored to avoid accidental starts.
    func handlePttTrigger(_ kind: TriggerKind) {
        switch (state, kind) {
        case (.idle, .longHold), (.error, .longHold):
            startRecording()
        case (.idle, .quickTap), (.error, .quickTap):
            log.info("PTT quick-tap from idle ignored")
        case (.recording, _):
            stopAndTranscribe()
        case (.transcribing, _):
            log.info("PTT \(String(describing: kind), privacy: .public) ignored while transcribing")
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
            startLevelMetering()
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
        stopLevelMetering()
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
                let raw = try await self.transcriber.transcribe(wav: url, settings: .fromDefaults())
                await MainActor.run {
                    self.lastRawTranscript = raw
                    self.log.info("transcribed (\(raw.count) chars)")
                    self.runEnhancementOrPaste(raw: raw, start: started, stop: stopped)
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

    /// Decides whether to run enhancement before paste, then either way
    /// writes a history row and pastes the final text.
    private func runEnhancementOrPaste(raw: String, start: Date?, stop: Date) {
        guard !raw.isEmpty else {
            self.lastTranscript = ""
            self.state = .idle
            self.handleResult("")
            return
        }
        guard
            UserDefaults.standard.bool(forKey: Defaults.enhanceTranscriptionKey),
            let service = enhancementService,
            let prompt = promptStore?.activePrompt
        else {
            finishWithRaw(raw: raw, start: start, stop: stop)
            return
        }

        let kind = Defaults.enhancementProvider
        guard let provider = makeProvider(for: kind) else {
            self.notify(title: "Enhancement skipped",
                        body: "\(kind.displayName) is not configured. Pasting raw transcript.")
            finishWithRaw(raw: raw, start: start, stop: stop)
            return
        }

        let model = Defaults.enhancementModel(for: kind)
        let useClipboard = Defaults.enhancementUseClipboardContext
        let useSelected  = Defaults.enhancementUseSelectedTextContext
        let clipboard = useClipboard ? NSPasteboard.general.string(forType: .string) : nil
        let selected  = useSelected ? SelectedTextService.currentSelectedText() : nil
        let rules = Defaults.loadDictionaryRules() ?? []

        enhancementTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.enhance(
                    rawText: raw,
                    prompt: prompt,
                    provider: provider,
                    kind: kind,
                    model: model,
                    selectedText: selected,
                    clipboardText: clipboard,
                    dictionaryRules: rules,
                    language: Defaults.language,
                    retryOnTimeout: Defaults.enhancementRetryOnTimeout
                )
                self.finishWithEnhanced(raw: raw, result: result, start: start, stop: stop)
            } catch let err as EnhancementError where err == .cancelled {
                self.log.info("enhancement cancelled — pasting raw")
                self.finishWithRaw(raw: raw, start: start, stop: stop)
            } catch {
                self.log.error("enhancement failed: \(error.localizedDescription, privacy: .public)")
                self.notify(title: "Enhancement failed", body: error.localizedDescription)
                self.finishWithRaw(raw: raw, start: start, stop: stop)
            }
            self.enhancementTask = nil
        }
    }

    private func finishWithEnhanced(
        raw: String, result: EnhancementResult, start: Date?, stop: Date
    ) {
        self.lastTranscript = result.enhancedText
        self.state = .idle
        let words = raw.split(whereSeparator: { $0.isWhitespace }).count
        let duration = start.map { stop.timeIntervalSince($0) } ?? 0
        let modelName = URL(fileURLWithPath: Defaults.modelPath).lastPathComponent
        let record = HistoryRecord(
            timestamp: start ?? stop,
            text: raw,
            words: words,
            durationSec: max(0, duration),
            modelName: modelName,
            language: Defaults.language,
            enhancedText: result.enhancedText,
            promptName: result.promptName,
            provider: result.provider.displayName,
            enhancementModel: result.modelName,
            enhancementDurationSec: result.durationSec
        )
        history.append(record)
        handleResult(result.enhancedText)
    }

    private func finishWithRaw(raw: String, start: Date?, stop: Date) {
        self.lastTranscript = raw
        self.state = .idle
        recordHistory(text: raw, start: start, stop: stop)
        handleResult(raw)
    }

    /// Re-runs enhancement on `lastRawTranscript` using the currently active
    /// prompt — not the prompt that was active during the original
    /// transcription. Updates the most recent history row in place.
    func reEnhanceLast() {
        guard !lastRawTranscript.isEmpty else {
            log.info("re-enhance: nothing to re-enhance")
            return
        }
        guard let service = enhancementService, let prompt = promptStore?.activePrompt else {
            log.info("re-enhance: no service/prompt configured")
            return
        }
        let kind = Defaults.enhancementProvider
        guard let provider = makeProvider(for: kind) else {
            notify(title: "Enhancement skipped",
                   body: "\(kind.displayName) is not configured.")
            return
        }
        let model = Defaults.enhancementModel(for: kind)
        let raw = lastRawTranscript

        // If a previous enhancement is still running, cancel it first.
        // The orchestrator maps cancellation to .cancelled, the in-flight
        // task's catch arm pastes the raw transcript and exits cleanly.
        enhancementTask?.cancel()

        state = .transcribing
        enhancementTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.enhance(
                    rawText: raw,
                    prompt: prompt,
                    provider: provider,
                    kind: kind,
                    model: model,
                    selectedText: nil,
                    clipboardText: nil,
                    dictionaryRules: Defaults.loadDictionaryRules() ?? [],
                    language: Defaults.language,
                    retryOnTimeout: Defaults.enhancementRetryOnTimeout
                )
                self.lastTranscript = result.enhancedText
                self.state = .idle
                if let last = self.history.records.first, last.text == raw {
                    var updated = last
                    updated.enhancedText = result.enhancedText
                    updated.promptName = result.promptName
                    updated.provider = result.provider.displayName
                    updated.enhancementModel = result.modelName
                    updated.enhancementDurationSec = result.durationSec
                    self.history.replaceLast(updated)
                } else {
                    // History was cleared or the top row is unrelated to
                    // the cached raw transcript; append a new row rather
                    // than corrupt an existing one.
                    let words = raw.split(whereSeparator: { $0.isWhitespace }).count
                    let modelName = URL(fileURLWithPath: Defaults.modelPath).lastPathComponent
                    let record = HistoryRecord(
                        timestamp: Date(),
                        text: raw,
                        words: words,
                        durationSec: 0,
                        modelName: modelName,
                        language: Defaults.language,
                        enhancedText: result.enhancedText,
                        promptName: result.promptName,
                        provider: result.provider.displayName,
                        enhancementModel: result.modelName,
                        enhancementDurationSec: result.durationSec
                    )
                    self.history.append(record)
                }
                self.handleResult(result.enhancedText)
            } catch {
                self.state = .idle
                self.log.error("re-enhance failed: \(error.localizedDescription, privacy: .public)")
                self.notify(title: "Re-enhance failed", body: error.localizedDescription)
            }
            self.enhancementTask = nil
        }
    }

    private func makeProvider(for kind: EnhancementProviderKind) -> EnhancementProvider? {
        let timeout = Defaults.enhancementTimeout(for: kind)
        switch kind {
        case .anthropic:
            guard let key = KeychainStore.loadAPIKey(for: .anthropic), !key.isEmpty else { return nil }
            return AnthropicClient(apiKey: key, timeoutSeconds: timeout)
        case .openAI:
            guard let key = KeychainStore.loadAPIKey(for: .openAI), !key.isEmpty else { return nil }
            return OpenAIChatClient.openAI(apiKey: key, timeoutSeconds: timeout)
        case .openRouter:
            guard let key = KeychainStore.loadAPIKey(for: .openRouter), !key.isEmpty else { return nil }
            return OpenAIChatClient.openRouter(apiKey: key, timeoutSeconds: timeout)
        case .ollama:
            guard let url = URL(string: Defaults.enhancementOllamaBaseURL) else { return nil }
            return OllamaClient(baseURL: url, timeoutSeconds: timeout)
        case .claudeCodeCLI:
            return ClaudeCodeCLIClient(args: Defaults.enhancementClaudeCodeCLIArgs, timeoutSeconds: timeout)
        }
    }

    /// Hard-cancel an in-flight recording without producing a transcript or history row.
    /// Bound to Esc by `ShortcutManager`.
    func cancel() {
        if case .recording = state {
            stopLevelMetering()
            recorder.stop()
            try? FileManager.default.removeItem(at: recordingURL)
            recordingStart = nil
            state = .idle
            log.info("recording cancelled")
            playSound(named: "Funk")
            return
        }
        if case .transcribing = state, let task = enhancementTask {
            task.cancel()
            log.info("enhancement cancellation requested")
            return
        }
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

    /// 30 Hz polling of the recorder's averagePower with EMA smoothing.
    /// The smoothed value is published on the main actor for the HUD bars.
    private func startLevelMetering() {
        levelTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let raw = self.recorder.currentPower()
            let alpha: Float = 0.3
            self.audioLevel = self.audioLevel + alpha * (raw - self.audioLevel)
        }
        levelTimer = timer
        timer.resume()
    }

    private func stopLevelMetering() {
        levelTimer?.cancel()
        levelTimer = nil
        audioLevel = 0
    }
}
