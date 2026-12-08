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
    // Last notify() message, kept on screen because a beep alone does not say what went wrong.
    @Published private(set) var lastNotice: String?

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let paster = Paster()
    private let pttMonitor = PushToTalkMonitor()
    private var shortcuts: ShortcutManager?
    private var floatingHUD: FloatingHUDWindowController?
    private let log = Log.category("Controller")
    let history = HistoryStore()
    let audioLevel = AudioLevel()
    // Not @Published: always set before `state` flips to `.recording`, whose publish re-renders readers.
    private(set) var recordingStart: Date?
    private var levelTimer: DispatchSourceTimer?
    // True only while the running recording was started by a push-to-talk long-hold.
    private var pttStartedRecording = false
    // Key-down time of a silent capture (captureOnKeyDown) not yet promoted to a recording.
    private var silentCaptureStart: Date?

    let enhancementService = EnhancementService()
    let promptStore = PromptStore()

    private var enhancementTask: Task<Void, Never>?
    // Set only while whisper-cli runs; cleared before enhancement starts, so cancel() can tell the phases apart.
    private var transcriptionTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?

    private var recordingURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recording.wav")
    }

    init() {
        AudioRecorder.restoreInputLeftByPreviousRun()
        // stop() puts the system default input back, for a recording or a silent capture alike.
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recorder.stop()
                // The last dictation's history write may still be queued.
                self?.history.waitForPendingWrites()
            }
        }
        pttMonitor.onLongHold = { [weak self] in self?.handlePttTrigger(.longHold) }
        pttMonitor.onQuickTap = { [weak self] in self?.handlePttTrigger(.quickTap) }
        pttMonitor.onChordAfterHold = { [weak self] in self?.handlePttChordAfterHold() }
        pttMonitor.onPressBegan = { [weak self] in self?.handlePttPressBegan() }
        pttMonitor.onPressAborted = { [weak self] in self?.handlePttPressAborted() }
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
            if silentCaptureStart != nil {
                promoteSilentCapture()
            } else {
                startRecording(fromPtt: true)
            }
        case (.idle, .quickTap), (.error, .quickTap):
            log.info("PTT quick-tap from idle ignored")
        case (.recording, _):
            stopAndTranscribe()
        case (.transcribing, _):
            log.info("PTT \(String(describing: kind), privacy: .public) ignored while transcribing")
        }
    }

    /// A click, key or scroll right after the long-hold means the hold was
    /// part of a chord (⌥-click, ⌥-drag): discard the recording it started.
    func handlePttChordAfterHold() {
        guard pttStartedRecording, case .recording = state else { return }
        log.info("recording discarded: chord after long-hold")
        cancel()
    }

    /// captureOnKeyDown: record from key-down so speech in the hold window is
    /// kept. Silent until the long-hold promotes it; never prompts for the mic.
    func handlePttPressBegan() {
        guard Defaults.captureOnKeyDown, silentCaptureStart == nil else { return }
        switch state {
        case .idle, .error: break
        case .recording, .transcribing: return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        // The long-hold reports what is missing; key-down just stays off the mic.
        guard dictationBlocker() == nil else { return }
        let started = Date()
        let uid = Defaults.audioInputDevice
        do {
            try recorder.start(writingTo: recordingURL, deviceUID: uid.isEmpty ? nil : uid)
            silentCaptureStart = started
        } catch {
            log.error("silent capture failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func handlePttPressAborted() {
        discardSilentCapture()
    }

    private func discardSilentCapture() {
        guard silentCaptureStart != nil else { return }
        recorder.stop()
        try? FileManager.default.removeItem(at: recordingURL)
        silentCaptureStart = nil
    }

    private func promoteSilentCapture() {
        recordingStart = silentCaptureStart
        silentCaptureStart = nil
        pttStartedRecording = true
        lastNotice = nil
        state = .recording
        startLevelMetering()
        log.info("recording (promoted from key-down capture)")
        playSound(named: "Tink")
        performHaptic()
    }

    private func dictationBlocker() -> String? {
        SetupStatus.current().dictationBlocker(modelPath: Defaults.modelPath, whisperCliPath: Defaults.whisperCliPath)
    }

    private func startRecording(fromPtt: Bool = false) {
        // Recording without a model or whisper-cli would only end in a failed transcription.
        if let blocker = dictationBlocker() {
            state = .error(blocker)
            notify(title: "Setup incomplete", body: blocker)
            return
        }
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
            self.beginCapture(fromPtt: fromPtt)
        }
    }

    private func beginCapture(fromPtt: Bool) {
        // A second recorder.start would leak the first and lose the input device to restore.
        discardSilentCapture()
        let url = recordingURL
        do {
            let uid = Defaults.audioInputDevice
            try recorder.start(writingTo: url, deviceUID: uid.isEmpty ? nil : uid)
            recordingStart = Date()
            pttStartedRecording = fromPtt
            lastNotice = nil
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

    // Whisper invents text for near-empty audio, so shorter recordings are discarded.
    static let minimumRecordingDuration: TimeInterval = 0.3

    private func stopAndTranscribe() {
        if let started = recordingStart, Date().timeIntervalSince(started) < Self.minimumRecordingDuration {
            log.info("recording shorter than \(Self.minimumRecordingDuration)s discarded")
            cancel()
            return
        }
        pttStartedRecording = false
        stopLevelMetering()
        recorder.stop()
        state = .transcribing
        playSound(named: "Pop")
        performHaptic()
        let url = recordingURL
        let started = recordingStart
        recordingStart = nil
        let stopped = Date()
        transcriptionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let raw = try await self.transcriber.transcribe(wav: url, settings: .fromDefaults())
                await MainActor.run {
                    // cancel() already reset state and cleared the handle; a newer recording may own them now.
                    guard !Task.isCancelled else { return }
                    self.transcriptionTask = nil
                    // A silent take must not wipe what re-paste and re-enhance work from.
                    if !raw.isEmpty { self.lastRawTranscript = raw }
                    self.log.info("transcribed (\(raw.count) chars)")
                    self.runEnhancementOrPaste(raw: raw, start: started, stop: stopped)
                }
            } catch {
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    self.transcriptionTask = nil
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
            self.state = .idle
            self.handleResult("")
            return
        }
        guard
            UserDefaults.standard.bool(forKey: Defaults.enhanceTranscriptionKey),
            let prompt = promptStore.activePrompt
        else {
            finishWithRaw(raw: raw, start: start, stop: stop)
            return
        }

        let kind = Defaults.enhancementProvider
        guard let provider = kind.makeProvider() else {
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
                let result = try await self.enhancementService.enhance(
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
        appendHistory(raw: raw, start: start, stop: stop, enhancement: result)
        handleResult(result.enhancedText)
    }

    private func finishWithRaw(raw: String, start: Date?, stop: Date) {
        self.lastTranscript = raw
        self.state = .idle
        appendHistory(raw: raw, start: start, stop: stop, enhancement: nil)
        handleResult(raw)
    }

    /// Re-runs enhancement on `lastRawTranscript` using the currently active
    /// prompt — not the prompt that was active during the original
    /// transcription. Updates the most recent history row in place.
    func reEnhanceLast() {
        // Only from rest: otherwise it races the recorder or an in-flight enhancement.
        switch state {
        case .idle, .error:
            break
        case .recording, .transcribing:
            log.info("re-enhance ignored in state \(self.state.description, privacy: .public)")
            return
        }
        guard !lastRawTranscript.isEmpty else {
            log.info("re-enhance: nothing to re-enhance")
            return
        }
        guard let prompt = promptStore.activePrompt else {
            log.info("re-enhance: no active prompt")
            return
        }
        let kind = Defaults.enhancementProvider
        guard let provider = kind.makeProvider() else {
            notify(title: "Enhancement skipped",
                   body: "\(kind.displayName) is not configured.")
            return
        }
        let model = Defaults.enhancementModel(for: kind)
        let raw = lastRawTranscript

        state = .transcribing
        enhancementTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.enhancementService.enhance(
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
                    // than corrupt an existing one. No start: stamped now, duration 0.
                    self.appendHistory(raw: raw, start: nil, stop: Date(), enhancement: result)
                }
                self.handleResult(result.enhancedText)
            } catch let err as EnhancementError where err == .cancelled {
                self.state = .idle
                self.log.info("re-enhance cancelled")
            } catch {
                self.state = .idle
                self.log.error("re-enhance failed: \(error.localizedDescription, privacy: .public)")
                self.notify(title: "Re-enhance failed", body: error.localizedDescription)
            }
            self.enhancementTask = nil
        }
    }

    /// Bound to Esc by `ShortcutManager`. While recording, discards the recording;
    /// while whisper-cli runs, kills it. Both return to idle with no paste and no
    /// history row. While an enhancement runs (after dictation or re-enhance), cancels
    /// it — after dictation the raw transcript is then pasted.
    func cancel() {
        if case .recording = state {
            pttStartedRecording = false
            stopLevelMetering()
            recorder.stop()
            try? FileManager.default.removeItem(at: recordingURL)
            recordingStart = nil
            state = .idle
            log.info("recording cancelled")
            playSound(named: "Funk")
            return
        }
        if case .transcribing = state, let task = transcriptionTask {
            task.cancel()
            transcriptionTask = nil
            state = .idle
            log.info("transcription cancelled")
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

    private func appendHistory(raw: String, start: Date?, stop: Date, enhancement: EnhancementResult?) {
        let words = raw.split(whereSeparator: { $0.isWhitespace }).count
        let duration = start.map { stop.timeIntervalSince($0) } ?? 0
        let record = HistoryRecord(
            timestamp: start ?? stop,
            text: raw,
            words: words,
            durationSec: max(0, duration),
            modelName: URL(fileURLWithPath: Defaults.modelPath).lastPathComponent,
            language: Defaults.language,
            enhancedText: enhancement?.enhancedText,
            promptName: enhancement?.promptName,
            provider: enhancement?.provider.displayName,
            enhancementModel: enhancement?.modelName,
            enhancementDurationSec: enhancement?.durationSec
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
                    self.log.error("paste failed: \(err.localizedDescription, privacy: .public)")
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
        log.error("\(title, privacy: .public): \(body, privacy: .public)")
        lastNotice = "\(title): \(body)"
        NSSound(named: "Basso")?.play()
    }

    /// 30 Hz polling of the recorder's averagePower with EMA smoothing.
    /// The smoothed value lives in `audioLevel`, observed only by the HUD bars.
    private func startLevelMetering() {
        levelTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.audioLevel.update(raw: self.recorder.currentPower())
        }
        levelTimer = timer
        timer.resume()
    }

    private func stopLevelMetering() {
        levelTimer?.cancel()
        levelTimer = nil
        audioLevel.reset()
    }
}
