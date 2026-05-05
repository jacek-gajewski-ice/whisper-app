import AppKit

/// Watches `.flagsChanged` events for the configured push-to-talk modifier and
/// reports press/release transitions on the main queue. The binding is
/// reloaded whenever Settings posts `.shortcutBindingsChanged`, and the
/// monitor pauses while the recorder UI is capturing a new combo so the user
/// can rebind PTT without it firing.
///
/// Requires Input Monitoring permission. On first call to
/// `addGlobalMonitorForEvents` for keyboard events, macOS prompts the user.
final class PushToTalkMonitor {
    /// Minimum hold duration before a press is reported. Quick taps shorter
    /// than this are swallowed so chord-style usage (e.g. ⌥-e for é) doesn't
    /// trigger a recording cycle on every keystroke.
    static let holdThreshold: TimeInterval = 0.15

    private var globalMonitor: Any?
    private var isHolding = false
    private var paused = false
    private var binding: ShortcutBinding = Defaults.binding(for: .pushToTalk)
    private let log = Log.category("PTT")
    private var pendingPress: DispatchWorkItem?
    private var pressFired = false

    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .shortcutBindingsChanged,
                       object: nil, queue: .main) { [weak self] _ in
            self?.binding = Defaults.binding(for: .pushToTalk)
            self?.resetHoldState()
            self?.log.info("PTT binding reloaded")
        }
        nc.addObserver(forName: .shortcutsRecordingChanged,
                       object: nil, queue: .main) { [weak self] note in
            let active = (note.userInfo?["active"] as? Bool) ?? false
            self?.paused = active
            if active { self?.resetHoldState() }
        }
    }

    func start() {
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
        }
        log.info("push-to-talk monitor started")
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
    }

    deinit { stop() }

    private func handle(_ event: NSEvent) {
        guard !paused, binding.isBareModifier else { return }
        guard binding.modifierFlags & ShortcutBinding.modBits != 0 else { return }
        let pressed = binding.matches(eventFlags: event.modifierFlags.rawValue)
        if pressed && !isHolding {
            isHolding = true
            schedulePressAfterHold()
        } else if !pressed && isHolding {
            isHolding = false
            if pendingPress != nil {
                // Released before the hold threshold — suppress the whole cycle.
                pendingPress?.cancel()
                pendingPress = nil
            } else if pressFired {
                pressFired = false
                DispatchQueue.main.async { [weak self] in self?.onRelease?() }
            }
        }
    }

    private func schedulePressAfterHold() {
        pendingPress?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingPress = nil
            guard self.isHolding else { return }
            self.pressFired = true
            self.onPress?()
        }
        pendingPress = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdThreshold, execute: work)
    }

    private func resetHoldState() {
        isHolding = false
        pendingPress?.cancel()
        pendingPress = nil
        if pressFired {
            pressFired = false
            DispatchQueue.main.async { [weak self] in self?.onRelease?() }
        }
    }
}
