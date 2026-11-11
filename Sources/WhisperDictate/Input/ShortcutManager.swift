import AppKit

/// Global keyboard shortcuts for the dictation pipeline. Bindings are loaded
/// from `Defaults` at construction and reloaded on `.shortcutBindingsChanged`,
/// so key presses never touch UserDefaults; the recorder UI pauses this monitor via
/// `.shortcutsRecordingChanged` so the user can rebind the same combo they're
/// trying to listen for.
@MainActor
final class ShortcutManager {
    private weak var controller: DictationController?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var paused = false
    private var bindings = ShortcutManager.loadBindings()
    private let log = Log.category("Shortcuts")

    init(controller: DictationController) {
        self.controller = controller
        NotificationCenter.default.addObserver(
            forName: .shortcutsRecordingChanged, object: nil, queue: .main
        ) { [weak self] note in
            let active = (note.userInfo?["active"] as? Bool) ?? false
            MainActor.assumeIsolated { self?.paused = active }
        }
        NotificationCenter.default.addObserver(
            forName: .shortcutBindingsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.bindings = ShortcutManager.loadBindings() }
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

    deinit {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        let kind = Self.action(keyCode: event.keyCode,
                               eventFlags: event.modifierFlags.rawValue,
                               bindings: bindings)
        switch kind {
        case .toggle:
            DispatchQueue.main.async { [weak self] in self?.controller?.toggle() }
        case .repaste:
            DispatchQueue.main.async { [weak self] in self?.controller?.repasteLast() }
        case .cancel:
            DispatchQueue.main.async { [weak self] in self?.controller?.cancel() }
        case .reEnhance:
            DispatchQueue.main.async { [weak self] in self?.controller?.reEnhanceLast() }
        case .pushToTalk, nil:
            break
        }
    }

    /// Order matters: when two kinds share a combo, the earlier one wins.
    nonisolated private static let keyDownKinds: [ShortcutKind] = [.toggle, .repaste, .cancel, .reEnhance]

    nonisolated private static func loadBindings() -> [ShortcutKind: ShortcutBinding] {
        Dictionary(uniqueKeysWithValues: keyDownKinds.map { ($0, Defaults.binding(for: $0)) })
    }

    /// The shortcut a key-down triggers, or nil. Bare-modifier and unbound
    /// bindings never match.
    nonisolated static func action(keyCode: UInt16, eventFlags: UInt,
                                   bindings: [ShortcutKind: ShortcutBinding]) -> ShortcutKind? {
        keyDownKinds.first { kind in
            guard let b = bindings[kind], !b.isBareModifier, !b.isUnbound else { return false }
            return keyCode == b.keyCode && b.matches(eventFlags: eventFlags)
        }
    }
}
