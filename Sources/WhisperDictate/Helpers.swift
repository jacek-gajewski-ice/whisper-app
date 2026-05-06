import Foundation
import AppKit
import AVFoundation
import ApplicationServices
import IOKit.hid
import OSLog
import ServiceManagement

enum Log {
    static let subsystem = "com.gajewskij.WhisperDictate"
    static func category(_ name: String) -> Logger {
        Logger(subsystem: subsystem, category: name)
    }
}

enum Defaults {
    static let modelPathKey = "modelPath"
    static let whisperCliPathKey = "whisperCliPath"
    static let languageKey = "language"
    static let autoPasteKey = "autoPaste"
    static let playSoundsKey = "playSounds"
    static let enhanceTranscriptionKey = "enhanceTranscription"
    static let hapticFeedbackKey = "hapticFeedback"
    static let audioInputDeviceKey = "audioInputDevice"
    static let dictionaryRulesKey = "dictionaryRules"
    static let pushToTalkBindingKey = "shortcut.pushToTalk"
    static let toggleBindingKey     = "shortcut.toggle"
    static let repasteBindingKey    = "shortcut.repaste"
    static let cancelBindingKey     = "shortcut.cancel"

    static let defaultModelPath = "~/.local/share/whisper/ggml-large-v3-turbo.bin"
    static let homebrewWhisperCliPath = "/opt/homebrew/bin/whisper-cli"
    static let defaultLanguage = "pl"

    /// Path to whisper-cli shipped inside the .app bundle (set up by build.sh).
    /// Returns nil for dev builds where bundling was skipped. ggml backends
    /// (.so files) live in the same directory; ggml's loader probes the
    /// executable's dir, so colocating them with whisper-cli is sufficient.
    static var bundledWhisperCliPath: String? {
        let path = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/whisper/bin/whisper-cli")
            .path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    /// Default whisper-cli the app will use when the user hasn't set an override:
    /// the bundled copy if available, otherwise the Homebrew install.
    static var defaultWhisperCliPath: String {
        bundledWhisperCliPath ?? homebrewWhisperCliPath
    }

    static let modelDownloadURL =
        "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin"

    static var modelPath: String {
        (UserDefaults.standard.string(forKey: modelPathKey) ?? defaultModelPath).expandingTildeInPath
    }
    static var whisperCliPath: String {
        if let saved = UserDefaults.standard.string(forKey: whisperCliPathKey), !saved.isEmpty {
            return saved.expandingTildeInPath
        }
        return defaultWhisperCliPath
    }
    static var language: String {
        UserDefaults.standard.string(forKey: languageKey) ?? defaultLanguage
    }
    static var autoPaste: Bool {
        UserDefaults.standard.object(forKey: autoPasteKey) as? Bool ?? true
    }
    static var playSounds: Bool {
        UserDefaults.standard.object(forKey: playSoundsKey) as? Bool ?? true
    }
    static var hapticFeedback: Bool {
        UserDefaults.standard.object(forKey: hapticFeedbackKey) as? Bool ?? false
    }
    static var audioInputDevice: String {
        UserDefaults.standard.string(forKey: audioInputDeviceKey) ?? ""
    }

    static func loadDictionaryRules() -> [MockDictRule]? {
        guard let data = UserDefaults.standard.data(forKey: dictionaryRulesKey) else { return nil }
        return try? JSONDecoder().decode([MockDictRule].self, from: data)
    }

    static func saveDictionaryRules(_ rules: [MockDictRule]) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        UserDefaults.standard.set(data, forKey: dictionaryRulesKey)
    }

    static func binding(for kind: ShortcutKind) -> ShortcutBinding {
        if let data = UserDefaults.standard.data(forKey: kind.defaultsKey),
           let decoded = try? JSONDecoder().decode(ShortcutBinding.self, from: data) {
            return decoded
        }
        return kind.defaultBinding
    }

    static func saveBinding(_ binding: ShortcutBinding, for kind: ShortcutKind) {
        guard let data = try? JSONEncoder().encode(binding) else { return }
        UserDefaults.standard.set(data, forKey: kind.defaultsKey)
    }
}

enum Permissions {
    static var micGranted: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }
    static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func requestMicrophone(_ completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    @discardableResult
    static func requestInputMonitoring() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    @discardableResult
    static func requestAccessibility() -> Bool {
        let opts: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ]
        return AXIsProcessTrustedWithOptions(opts)
    }
}

enum PrivacyPane: String {
    case microphone      = "Privacy_Microphone"
    case inputMonitoring = "Privacy_ListenEvent"
    case accessibility   = "Privacy_Accessibility"
}

enum SystemSettings {
    static func openPrivacyPane(_ pane: PrivacyPane) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Login-item registration via `SMAppService.mainApp`. The OS associates the
/// registration with this app's signing identity, so the self-signed cert from
/// `setup-cert.sh` keeps the entry valid across rebuilds (same as TCC).
enum LaunchAtLogin {
    private static let log = Log.category("LaunchAtLogin")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled { try service.register() }
            } else {
                if service.status == .enabled { try service.unregister() }
            }
        } catch {
            log.error("Failed to \(enabled ? "register" : "unregister", privacy: .public) login item: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension String {
    var expandingTildeInPath: String { (self as NSString).expandingTildeInPath }
}
