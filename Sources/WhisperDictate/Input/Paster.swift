import Foundation
import AppKit
import ApplicationServices

enum PasterError: LocalizedError {
    case accessibilityNotTrusted

    var errorDescription: String? {
        switch self {
        case .accessibilityNotTrusted:
            return "Accessibility permission not granted; cannot synthesize ⌘V."
        }
    }
}

final class Paster {
    /// How long the target app gets to read the pasteboard before the old contents go back.
    static let defaultRestoreDelay: TimeInterval = 0.5
    /// nspasteboard.org marker: clipboard managers skip items carrying this type.
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let log = Log.category("Paster")
    private let pasteboard: NSPasteboard
    private let restoreDelay: TimeInterval
    // Clipboard contents from before our first write; kept across back-to-back pastes.
    private var pendingSnapshot: [[NSPasteboard.PasteboardType: Data]]?
    private var changeCountAfterWrite = 0
    private var pendingRestore: DispatchWorkItem?

    init(pasteboard: NSPasteboard = .general, restoreDelay: TimeInterval = Paster.defaultRestoreDelay) {
        self.pasteboard = pasteboard
        self.restoreDelay = restoreDelay
    }

    /// Writes `text` to the pasteboard and synthesizes ⌘V into the foreground app.
    /// Calls `completion` on the main queue with `nil` on success, or an error
    /// if Accessibility wasn't granted (text still on the clipboard either way).
    func pasteText(_ text: String, completion: @escaping (Error?) -> Void) {
        // Prompt-on-first-use so macOS surfaces the Accessibility dialog the
        // very first time we try to paste.
        guard Permissions.requestAccessibility() else {
            // No paste will happen, so the clipboard is the user's only copy: never restore over it.
            copyOnly(text)
            log.error("Accessibility not trusted yet — text on clipboard, paste manually with ⌘V")
            DispatchQueue.main.async { completion(PasterError.accessibilityNotTrusted) }
            return
        }
        let restore = Defaults.restoreClipboardAfterPaste
        writeForPaste(text, restore: restore)

        // Small delay so the pasteboard write settles before we synthesize keys.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.postCommandV()
            if restore { self.scheduleRestore() }
            completion(nil)
        }
    }

    func copyOnly(_ text: String) {
        dropPendingRestore()
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Writes the transcript for an automatic paste. With `restore`, snapshots the
    /// clipboard first, unless a snapshot from a paste moments ago is still pending.
    func writeForPaste(_ text: String, restore: Bool) {
        pendingRestore?.cancel()
        pendingRestore = nil
        guard restore else {
            copyOnly(text)
            return
        }
        // Someone else wrote since our last paste: the pending snapshot is stale.
        if pendingSnapshot == nil || pasteboard.changeCount != changeCountAfterWrite {
            pendingSnapshot = snapshot()
        }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: Self.transientType)
        changeCountAfterWrite = pasteboard.changeCount
    }

    func scheduleRestore() {
        pendingRestore?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restoreIfUnchanged() }
        pendingRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay, execute: work)
    }

    private func restoreIfUnchanged() {
        pendingRestore = nil
        guard let items = pendingSnapshot else { return }
        pendingSnapshot = nil
        guard pasteboard.changeCount == changeCountAfterWrite else {
            log.info("clipboard changed since paste; not restoring")
            return
        }
        pasteboard.clearContents()
        let restored = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pasteboard.writeObjects(restored) }
    }

    private func snapshot() -> [[NSPasteboard.PasteboardType: Data]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            var types: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { types[type] = data }
            }
            return types
        }
    }

    private func dropPendingRestore() {
        pendingRestore?.cancel()
        pendingRestore = nil
        pendingSnapshot = nil
    }

    private func postCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 0x09 // kVK_ANSI_V
        let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
