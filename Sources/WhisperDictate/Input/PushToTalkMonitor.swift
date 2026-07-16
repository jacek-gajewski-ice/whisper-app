import AppKit

/// Watches `.flagsChanged` events for the configured push-to-talk modifier and
/// reports two distinct gestures on the main queue: a long-hold (modifier held
/// past the threshold without any other key/click) and a quick-tap (modifier
/// pressed and released under the threshold without chord activity).
///
/// Chord detection: any keyDown / mouseDown / extra-modifier event observed
/// while the configured modifier is down marks the press as dirty and
/// suppresses both callbacks. This is what makes ⌥-letter (é, ü, …) and
/// ⌥-click safe — they never trigger a recording cycle.
///
/// The binding is reloaded whenever Settings posts `.shortcutBindingsChanged`,
/// and the monitor pauses while the recorder UI is capturing a new combo so
/// the user can rebind PTT without it firing.
///
/// Requires Input Monitoring permission. On first call to
/// `addGlobalMonitorForEvents` for keyboard events, macOS prompts the user.
final class PushToTalkMonitor {
    /// Boundary between "quick tap" and "long hold". Releases before this fire
    /// `onQuickTap`; holds past this fire `onLongHold`.
    static let defaultHoldThreshold: TimeInterval = 0.35
    let holdThreshold: TimeInterval

    private struct ActivePress {
        let startedAt: Date
        var dirty: Bool = false
        var longHoldFired: Bool = false
        var workItem: DispatchWorkItem?
    }

    private var flagsGlobalMonitor: Any?
    private var flagsLocalMonitor: Any?
    private var interveningGlobalMonitor: Any?
    private var interveningLocalMonitor: Any?

    private var paused = false
    private var binding: ShortcutBinding = Defaults.binding(for: .pushToTalk)
    private var activePress: ActivePress?

    private let log = Log.category("PTT")

    var onLongHold: (() -> Void)?
    var onQuickTap: (() -> Void)?

    init(holdThreshold: TimeInterval = PushToTalkMonitor.defaultHoldThreshold) {
        self.holdThreshold = holdThreshold
        let nc = NotificationCenter.default
        nc.addObserver(forName: .shortcutBindingsChanged,
                       object: nil, queue: .main) { [weak self] _ in
            self?.binding = Defaults.binding(for: .pushToTalk)
            self?.resetActivePress()
            self?.log.info("PTT binding reloaded")
        }
        nc.addObserver(forName: .shortcutsRecordingChanged,
                       object: nil, queue: .main) { [weak self] note in
            let active = (note.userInfo?["active"] as? Bool) ?? false
            self?.paused = active
            if active { self?.resetActivePress() }
        }
    }

    func start() {
        guard flagsGlobalMonitor == nil else { return }

        flagsGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlags(event)
        }
        flagsLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlags(event)
            return event
        }

        let interveningMask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        interveningGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: interveningMask) { [weak self] event in
            self?.markDirty(reason: "global \(event.type.rawValue)")
        }
        interveningLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: interveningMask) { [weak self] event in
            self?.markDirty(reason: "local \(event.type.rawValue)")
            return event
        }

        log.info("push-to-talk monitor started")
    }

    func stop() {
        if let m = flagsGlobalMonitor { NSEvent.removeMonitor(m); flagsGlobalMonitor = nil }
        if let m = flagsLocalMonitor { NSEvent.removeMonitor(m); flagsLocalMonitor = nil }
        if let m = interveningGlobalMonitor { NSEvent.removeMonitor(m); interveningGlobalMonitor = nil }
        if let m = interveningLocalMonitor { NSEvent.removeMonitor(m); interveningLocalMonitor = nil }
    }

    deinit { stop() }

    private func handleFlags(_ event: NSEvent) {
        guard !paused, binding.isBareModifier else { return }
        guard binding.modifierFlags & ShortcutBinding.modBits != 0 else { return }

        let pressed = binding.matches(eventFlags: event.modifierFlags.rawValue)
        let activeMods = event.modifierFlags.rawValue & ShortcutBinding.modBits
        let bindingMods = binding.modifierFlags & ShortcutBinding.modBits

        if pressed && activePress == nil {
            beginPress()
            return
        }

        if activePress != nil {
            // Any change to the modifier set while we're tracking a press is
            // potentially dirtying. The binding's exact-match rule means an
            // extra modifier (⌥+⌘) makes `pressed` flip false even though the
            // bound modifier is still down — treat that as a chord.
            if !pressed {
                let stillHoldingBoundModifier = (activeMods & bindingMods) == bindingMods
                if stillHoldingBoundModifier {
                    // Extra modifier added — chord. Stay tracking until release.
                    markDirty(reason: "extra modifier")
                } else {
                    // Bound modifier released — finalize.
                    endPress()
                }
            }
        }
    }

    private func beginPress() {
        let startedAt = Date()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard var p = self.activePress, !p.dirty else { return }
            p.longHoldFired = true
            p.workItem = nil
            self.activePress = p
            self.log.info("PTT long-hold")
            self.onLongHold?()
        }
        activePress = ActivePress(startedAt: startedAt, dirty: false, longHoldFired: false, workItem: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + holdThreshold, execute: work)
    }

    private func endPress() {
        guard let p = activePress else { return }
        p.workItem?.cancel()
        activePress = nil

        if p.longHoldFired {
            return
        }
        if p.dirty {
            log.info("PTT press suppressed (chord)")
            return
        }
        let elapsed = Date().timeIntervalSince(p.startedAt)
        if elapsed < holdThreshold {
            log.info("PTT quick-tap (\(Int(elapsed * 1000))ms)")
            DispatchQueue.main.async { [weak self] in self?.onQuickTap?() }
        }
        // else: between thresholds (shouldn't happen — work item would have fired).
    }

    private func markDirty(reason: String) {
        guard var p = activePress, !p.dirty else { return }
        p.dirty = true
        p.workItem?.cancel()
        p.workItem = nil
        activePress = p
    }

    private func resetActivePress() {
        activePress?.workItem?.cancel()
        activePress = nil
    }

    // MARK: - Test seams

    /// Test-only: feed raw modifier flags into the press/release state machine
    /// without depending on NSEvent construction.
    func _testFeedFlags(rawFlags: UInt) {
        guard !paused, binding.isBareModifier else { return }
        guard binding.modifierFlags & ShortcutBinding.modBits != 0 else { return }

        let pressed = binding.matches(eventFlags: rawFlags)
        let activeMods = rawFlags & ShortcutBinding.modBits
        let bindingMods = binding.modifierFlags & ShortcutBinding.modBits

        if pressed && activePress == nil {
            beginPress()
            return
        }
        if activePress != nil && !pressed {
            let stillHoldingBoundModifier = (activeMods & bindingMods) == bindingMods
            if stillHoldingBoundModifier {
                markDirty(reason: "test extra modifier")
            } else {
                endPress()
            }
        }
    }

    /// Test-only: simulate an intervening keyDown / mouseDown.
    func _testMarkDirty() {
        markDirty(reason: "test intervening")
    }

    /// Test-only: override the binding without going through Defaults.
    func _testSetBinding(_ b: ShortcutBinding) {
        self.binding = b
    }
}
