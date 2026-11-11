import Foundation

/// Smoothed microphone level, kept off `DictationController` so its 30 Hz
/// updates re-render only the views that observe it.
@MainActor
final class AudioLevel: ObservableObject {
    @Published private(set) var value: Float = 0

    func update(raw: Float) {
        let alpha: Float = 0.3
        value = value + alpha * (raw - value)
    }

    func reset() {
        value = 0
    }
}
