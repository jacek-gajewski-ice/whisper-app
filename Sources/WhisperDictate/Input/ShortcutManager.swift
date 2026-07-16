import AppKit

/// Global keyboard shortcuts for the dictation pipeline. Each invocation reads
/// the live binding from `Defaults`; the recorder UI pauses this monitor via
/// `.shortcutsRecordingChanged` so the user can rebind the same combo they're
/// trying to listen for.
@MainActor
final class ShortcutManager {
    private weak var controller: DictationController?
    private var globalMonitor: Any?
    private var localMonitor: Any?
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
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
        }
        // Local monitor handles events delivered to our own app (so Esc /
        // toggle / re-paste keep working when the dashboard window is
        // frontmost). Returning the event preserves normal propagation —
        // the in-window text editors keep receiving keystrokes.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return event
        }
        log.info("shortcuts installed (global + local)")
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
    }

    deinit {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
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
            DispatchQueue.main.async { [weak self] in self?.controller?.reEnhanceLast() }
        }
    }

    private func matches(_ kind: ShortcutKind, keyCode: UInt16, eventFlags: UInt) -> Bool {
        let b = Defaults.binding(for: kind)
        guard !b.isBareModifier else { return false }
        guard b.keyCode != 0 else { return false }   // unbound
        return keyCode == b.keyCode && b.matches(eventFlags: eventFlags)
    }
}
