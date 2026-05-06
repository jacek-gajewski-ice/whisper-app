import AppKit

/// Global keyboard shortcuts for the dictation pipeline. Each invocation reads
/// the live binding from `Defaults`; the recorder UI pauses this monitor via
/// `.shortcutsRecordingChanged` so the user can rebind the same combo they're
/// trying to listen for.
@MainActor
final class ShortcutManager {
    private weak var controller: DictationController?
    private var monitor: Any?
    private var paused = false
    private let log = Log.category("Shortcuts")

    init(controller: DictationController) {
        self.controller = controller
        NotificationCenter.default.addObserver(
            forName: .shortcutsRecordingChanged, object: nil, queue: .main
        ) { [weak self] note in
            let active = (note.userInfo?["active"] as? Bool) ?? false
            MainActor.assumeIsolated { self?.paused = active }
        }
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
        }
        log.info("global shortcuts installed")
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }

    deinit {
        if let m = monitor { NSEvent.removeMonitor(m) }
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        let raw = event.modifierFlags.rawValue
        let kc = event.keyCode

        if matches(.toggle, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.toggle() }
        } else if matches(.repaste, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.repasteLast() }
        } else if matches(.cancel, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.cancel() }
        } else if matches(.reEnhance, keyCode: kc, eventFlags: raw) {
            // TODO Task 18: wire reEnhanceLast() — controller method doesn't exist yet.
            DispatchQueue.main.async { _ = self }
        }
    }

    private func matches(_ kind: ShortcutKind, keyCode: UInt16, eventFlags: UInt) -> Bool {
        let b = Defaults.binding(for: kind)
        guard !b.isBareModifier else { return false }
        guard b.keyCode != 0 else { return false }   // unbound
        return keyCode == b.keyCode && b.matches(eventFlags: eventFlags)
    }
}
