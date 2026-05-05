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
    private let log = Log.category("Paster")

    /// Writes `text` to the pasteboard and synthesizes ⌘V into the foreground app.
    /// Calls `completion` on the main queue with `nil` on success, or an error
    /// if Accessibility wasn't granted (text still on the clipboard either way).
    func pasteText(_ text: String, completion: @escaping (Error?) -> Void) {
        copyOnly(text)

        // Prompt-on-first-use so macOS surfaces the Accessibility dialog the
        // very first time we try to paste.
        guard Permissions.requestAccessibility() else {
            log.error("Accessibility not trusted yet — text on clipboard, paste manually with ⌘V")
            DispatchQueue.main.async { completion(PasterError.accessibilityNotTrusted) }
            return
        }

        // Small delay so the pasteboard write settles before we synthesize keys.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.postCommandV()
            completion(nil)
        }
    }

    func copyOnly(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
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
