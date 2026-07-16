import AppKit
import Combine
import SwiftUI

/// Owns the floating recording HUD panel. Subscribes to `controller.$state`
/// and shows the panel while recording or transcribing, hides it otherwise.
///
/// The panel is `.nonactivatingPanel` so showing it never steals focus from
/// the app the user is dictating into — the synthetic ⌘V paste lands in the
/// previously-frontmost app, not in the HUD. `.fullScreenAuxiliary` keeps it
/// visible above fullscreen Spaces.
@MainActor
final class FloatingHUDWindowController {
    // unowned: the controller owns this window controller, so a strong
    // reference back would form a retain cycle.
    private unowned let controller: DictationController
    private var panel: NSPanel?
    private var stateSink: AnyCancellable?

    init(controller: DictationController) {
        self.controller = controller
        self.stateSink = controller.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.apply(state: state)
            }
    }

    deinit {
        stateSink?.cancel()
        Task { @MainActor [panel] in
            panel?.orderOut(nil)
        }
    }

    private func apply(state: DictationController.State) {
        switch state {
        case .recording, .transcribing:
            show()
        case .idle, .error:
            hide()
        }
    }

    private func show() {
        let panel = ensurePanel()
        positionOnActiveScreen(panel)
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 56),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false  // shadow is rendered by the SwiftUI view
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(rootView: FloatingHUD(controller: controller))
        host.frame = p.contentView?.bounds ?? .zero
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        panel = p
        return p
    }

    /// Pick the screen the cursor is on, fall back to the main screen, and
    /// center the panel horizontally 24pt above the bottom of the visible
    /// frame. Re-running this on every show handles the multi-monitor /
    /// "moved since last recording" case naturally.
    private func positionOnActiveScreen(_ panel: NSPanel) {
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) })
            ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = NSPoint(
            x: frame.midX - size.width / 2,
            y: frame.minY + 24
        )
        panel.setFrameOrigin(origin)
    }
}
