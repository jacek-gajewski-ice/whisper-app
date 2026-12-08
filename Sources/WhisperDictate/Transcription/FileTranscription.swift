import Foundation

/// The Transcribe page's job. App-level so a running job and its result survive navigating away.
@MainActor
final class FileTranscription: ObservableObject {
    enum Phase: Equatable {
        case idle
        case running
        case finished(String)
        case failed(String)
    }

    @Published private(set) var file: URL?
    // Per-file choice; dictation's global language stays untouched.
    @Published var language = Defaults.language
    @Published private(set) var phase: Phase = .idle

    private var task: Task<Void, Never>?
    private let transcriber = Transcriber()
    private let makeSettings: () -> TranscriberSettings

    init(makeSettings: @escaping () -> TranscriberSettings = TranscriberSettings.fromDefaults) {
        self.makeSettings = makeSettings
    }

    func select(_ url: URL) {
        cancel()
        file = url
    }

    func start() {
        guard task == nil, let file else { return }
        var settings = makeSettings()
        settings.language = language
        phase = .running
        task = Task { [transcriber] in
            let outcome: Phase
            do {
                outcome = .finished(try await transcriber.transcribe(wav: file, settings: settings, layout: .lines))
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            // cancel() has already reset the state, and a newer job may own `task` by now.
            guard !Task.isCancelled else { return }
            phase = outcome
            task = nil
        }
    }

    /// Kills whisper-cli; the file stays selected.
    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    func clear() {
        cancel()
        file = nil
    }
}
