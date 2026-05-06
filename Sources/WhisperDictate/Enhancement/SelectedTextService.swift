import Foundation
import ApplicationServices

/// Reads the selected text from the system focused element via the AX API.
/// Returns nil when AX isn't trusted, when there's no focused element, or
/// when the focused element has no selected text. We never auto-prompt here;
/// `Paster.pasteText` already triggers the AX prompt on first use.
enum SelectedTextService {
    static func currentSelectedText() -> String? {
        guard AXIsProcessTrusted() else { return nil }

        let system = AXUIElementCreateSystemWide()
        var focused: AnyObject?
        let focusErr = AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &focused)
        guard focusErr == .success, let element = focused else { return nil }

        var selected: AnyObject?
        let textErr = AXUIElementCopyAttributeValue(
            element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected)
        guard textErr == .success, let str = selected as? String, !str.isEmpty else {
            return nil
        }
        return str
    }
}
