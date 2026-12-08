import AppKit

/// Watches `.flagsChanged` events for the configured push-to-talk modifier and
/// reports two distinct gestures on the main queue: a long-hold (modifier held
/// past the threshold without any other key/click) and a quick-tap (modifier
/// pressed and released under the threshold without chord activity).
///
/// Chord detection: any keyDown / mouseDown / extra-modifier event observed
/// while the configured modifier is down marks the press as dirty and
/// suppresses both callbacks. This is what makes ⌥-letter (é, ü, …) and
/// ⌥-click safe — they never trigger a recording cycle. Chord activity within
/// `chordGrace` after the long-hold fired reports `onChordAfterHold` instead,
/// so ⌥-click / ⌥-scroll that happen just after the hold can undo it.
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
    /// After this long past the long-hold, a chord is treated as deliberate
    /// (e.g. clicking while dictating) and no longer reports `onChordAfterHold`.
    static let defaultChordGrace: TimeInterval = 1.5
    let chordGrace: TimeInterval

    private struct ActivePress {
        let startedAt: Date
        var dirty: Bool = false
        var longHoldFiredAt: Date?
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
    var onChordAfterHold: (() -> Void)?
    /// A fresh press of the bound modifier started.
    var onPressBegan: (() -> Void)?
    /// The press ended (or became a chord) before the long-hold fired.
    /// Delivered before `onQuickTap` of the same press.
    var onPressAborted: (() -> Void)?

    init(holdThreshold: TimeInterval = PushToTalkMonitor.defaultHoldThreshold,
         chordGrace: TimeInterval = PushToTalkMonitor.defaultChordGrace) {
        self.holdThreshold = holdThreshold
        self.chordGrace = chordGrace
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
            self?.handleFlags(rawFlags: event.modifierFlags.rawValue)
        }
        flagsLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlags(rawFlags: event.modifierFlags.rawValue)
            return event
        }

        let interveningMask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        interveningGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: interveningMask) { [weak self] event in
            if Self.isChordEvent(type: event.type, momentumPhase: event.momentumPhase) { self?.markDirty() }
        }
        interveningLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: interveningMask) { [weak self] event in
            if Self.isChordEvent(type: event.type, momentumPhase: event.momentumPhase) { self?.markDirty() }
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

    /// Trackpad momentum keeps scrolling after the fingers lift; it is not the user's hand.
    static func isChordEvent(type: NSEvent.EventType, momentumPhase: NSEvent.Phase) -> Bool {
        type != .scrollWheel || momentumPhase.isEmpty
    }

    // Internal rather than private so tests drive the same code path as the event monitors.
    func handleFlags(rawFlags: UInt) {
        guard !paused, binding.isBareModifier else { return }
        guard binding.modifierFlags & ShortcutBinding.modBits != 0 else { return }

        let pressed = binding.matches(eventFlags: rawFlags)
        let activeMods = rawFlags & ShortcutBinding.modBits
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
                    markDirty()
                } else {
                    // Bound modifier released — finalize.
                    endPress()
                }
            }
        }
    }

    private func beginPress() {
        // First, so a slow handler (recorder start) cannot eat into the hold window.
        onPressBegan?()
        let startedAt = Date()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard var p = self.activePress, !p.dirty else { return }
            p.longHoldFiredAt = Date()
            p.workItem = nil
            self.activePress = p
            self.log.info("PTT long-hold")
            self.onLongHold?()
        }
        activePress = ActivePress(startedAt: startedAt, workItem: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + holdThreshold, execute: work)
    }

    private func endPress() {
        guard let p = activePress else { return }
        p.workItem?.cancel()
        activePress = nil

        if p.longHoldFiredAt != nil {
            return
        }
        if p.dirty {
            log.info("PTT press suppressed (chord)")
            return
        }
        onPressAborted?()
        let elapsed = Date().timeIntervalSince(p.startedAt)
        if elapsed < holdThreshold {
            log.info("PTT quick-tap (\(Int(elapsed * 1000))ms)")
            DispatchQueue.main.async { [weak self] in self?.onQuickTap?() }
        }
        // else: between thresholds (shouldn't happen — work item would have fired).
    }

    private func markDirty() {
        guard var p = activePress, !p.dirty else { return }
        p.dirty = true
        p.workItem?.cancel()
        p.workItem = nil
        activePress = p
        if let firedAt = p.longHoldFiredAt {
            guard Date().timeIntervalSince(firedAt) <= chordGrace else { return }
            log.info("PTT chord after long-hold")
            onChordAfterHold?()
        } else {
            onPressAborted?()
        }
    }

    private func resetActivePress() {
        guard let p = activePress else { return }
        p.workItem?.cancel()
        activePress = nil
        // A press dropped mid-way must still release anything started on onPressBegan.
        if p.longHoldFiredAt == nil && !p.dirty { onPressAborted?() }
    }

    // MARK: - Test seams

    /// Test-only: simulate an intervening keyDown / mouseDown.
    func _testMarkDirty() {
        markDirty()
    }

    /// Test-only: override the binding without going through Defaults.
    func _testSetBinding(_ b: ShortcutBinding) {
        self.binding = b
    }
}
