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
    static let restoreClipboardAfterPasteKey = "restoreClipboardAfterPaste"
    static let playSoundsKey = "playSounds"
    static let enhanceTranscriptionKey = "enhanceTranscription"
    static let hapticFeedbackKey = "hapticFeedback"
    static let captureOnKeyDownKey = "captureOnKeyDown"
    static let vadEnabledKey = "vadEnabled"
    static let audioInputDeviceKey = "audioInputDevice"
    // UID of the system default input that a recording replaced; set until it is put back.
    static let inputDeviceToRestoreKey = "inputDeviceToRestore"
    static let dictionaryRulesKey = "dictionaryRules"
    static let historyRetentionDaysKey = "historyRetentionDays"
    static let pushToTalkBindingKey = "shortcut.pushToTalk"
    static let toggleBindingKey     = "shortcut.toggle"
    static let repasteBindingKey    = "shortcut.repaste"
    static let cancelBindingKey     = "shortcut.cancel"

    // MARK: - Enhancement (LLM post-processing)

    static let reEnhanceBindingKey                          = "shortcut.reEnhance"
    static let enhancementProviderKey                       = "enhancement.provider"
    static let enhancementSelectedPromptIdKey               = "enhancement.selectedPromptId"
    static let enhancementCustomPromptsKey                  = "enhancement.customPrompts"
    // Raw prompt data that failed to decode, kept before the seeds are saved over it.
    static let enhancementUnreadablePromptsKey              = enhancementCustomPromptsKey + ".unreadable"
    static let enhancementUseClipboardContextKey            = "enhancement.useClipboardContext"
    static let enhancementUseSelectedTextContextKey         = "enhancement.useSelectedTextContext"
    static let enhancementOllamaBaseURLKey                  = "enhancement.ollamaBaseURL"
    static let enhancementClaudeCodeCLIArgsKey              = "enhancement.claudeCodeCLIArgs"
    static let enhancementRetryOnTimeoutKey                 = "enhancement.retryOnTimeout"

    private static func providerScopedKey(_ base: String, _ provider: EnhancementProviderKind) -> String {
        "\(base).\(provider.rawValue)"
    }

    static func enhancementModelKey(for provider: EnhancementProviderKind) -> String {
        providerScopedKey("enhancement.model", provider)
    }

    static func enhancementTimeoutKey(for provider: EnhancementProviderKind) -> String {
        providerScopedKey("enhancement.timeoutSeconds", provider)
    }

    // MARK: - Enhancement accessors

    static var enhancementProvider: EnhancementProviderKind {
        guard let raw = UserDefaults.standard.string(forKey: enhancementProviderKey),
              let kind = EnhancementProviderKind(rawValue: raw) else {
            return .anthropic
        }
        return kind
    }

    static func setEnhancementProvider(_ kind: EnhancementProviderKind) {
        UserDefaults.standard.set(kind.rawValue, forKey: enhancementProviderKey)
    }

    static func enhancementModel(for provider: EnhancementProviderKind) -> String {
        UserDefaults.standard.string(forKey: enhancementModelKey(for: provider))
            ?? provider.defaultModel
    }

    static func setEnhancementModel(_ model: String, for provider: EnhancementProviderKind) {
        UserDefaults.standard.set(model, forKey: enhancementModelKey(for: provider))
    }

    static func enhancementTimeout(for provider: EnhancementProviderKind) -> Int {
        let v = UserDefaults.standard.object(forKey: enhancementTimeoutKey(for: provider)) as? Int
        return v ?? provider.defaultTimeoutSeconds
    }

    static func setEnhancementTimeout(_ seconds: Int, for provider: EnhancementProviderKind) {
        UserDefaults.standard.set(seconds, forKey: enhancementTimeoutKey(for: provider))
    }

    static var enhancementUseClipboardContext: Bool {
        UserDefaults.standard.bool(forKey: enhancementUseClipboardContextKey)
    }

    static var enhancementUseSelectedTextContext: Bool {
        UserDefaults.standard.bool(forKey: enhancementUseSelectedTextContextKey)
    }

    static var enhancementOllamaBaseURL: String {
        let v = UserDefaults.standard.string(forKey: enhancementOllamaBaseURLKey)
        return (v?.isEmpty == false ? v! : "http://localhost:11434")
    }

    static func setEnhancementOllamaBaseURL(_ url: String) {
        UserDefaults.standard.set(url, forKey: enhancementOllamaBaseURLKey)
    }

    static var enhancementClaudeCodeCLIArgs: [String] {
        if let data = UserDefaults.standard.data(forKey: enhancementClaudeCodeCLIArgsKey),
           let decoded = try? JSONDecoder().decode([String].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        // `--system-prompt` (not `--append-`) replaces claude's default
        // coding-agent persona; without it, claude treats the transcript as
        // a coding question and asks clarifying questions instead of
        // cleaning text. `--tools ""` + `--disable-slash-commands` +
        // `--setting-sources ""` keep the run free of CLAUDE.md auto-load,
        // skill resolution, and tool dispatch — none of which we want for a
        // simple text rewrite. Default model: Haiku (cheapest against
        // Pro/Max plan quota); the alias follows the newest Haiku.
        return [
            "claude",
            "-p", "{{user}}",
            "--system-prompt", "{{system}}",
            "--model", "haiku",
            "--setting-sources", "",
            "--disable-slash-commands",
            "--tools", "",
        ]
    }

    static func setEnhancementClaudeCodeCLIArgs(_ args: [String]) {
        guard let data = try? JSONEncoder().encode(args) else { return }
        UserDefaults.standard.set(data, forKey: enhancementClaudeCodeCLIArgsKey)
    }

    static var enhancementRetryOnTimeout: Bool {
        UserDefaults.standard.bool(forKey: enhancementRetryOnTimeoutKey)
    }

    static let defaultModelPath = "~/.local/share/whisper/ggml-large-v3-turbo.bin"
    static let homebrewWhisperCliPath = "/opt/homebrew/bin/whisper-cli"
    /// Every code whisper-cli accepts for `-l`, alphabetical by English name.
    static let whisperLanguages: [(code: String, label: String)] = [
        ("af", "Afrikaans"), ("sq", "Albanian"), ("am", "Amharic"), ("ar", "Arabic"), ("hy", "Armenian"),
        ("as", "Assamese"), ("az", "Azerbaijani"), ("ba", "Bashkir"), ("eu", "Basque"), ("be", "Belarusian"),
        ("bn", "Bengali"), ("bs", "Bosnian"), ("br", "Breton"), ("bg", "Bulgarian"), ("yue", "Cantonese"),
        ("ca", "Catalan"), ("zh", "Chinese"), ("hr", "Croatian"), ("cs", "Czech"), ("da", "Danish"),
        ("nl", "Dutch"), ("en", "English"), ("et", "Estonian"), ("fo", "Faroese"), ("fi", "Finnish"),
        ("fr", "French"), ("gl", "Galician"), ("ka", "Georgian"), ("de", "German"), ("el", "Greek"),
        ("gu", "Gujarati"), ("ht", "Haitian Creole"), ("ha", "Hausa"), ("haw", "Hawaiian"), ("he", "Hebrew"),
        ("hi", "Hindi"), ("hu", "Hungarian"), ("is", "Icelandic"), ("id", "Indonesian"), ("it", "Italian"),
        ("ja", "Japanese"), ("jw", "Javanese"), ("kn", "Kannada"), ("kk", "Kazakh"), ("km", "Khmer"),
        ("ko", "Korean"), ("lo", "Lao"), ("la", "Latin"), ("lv", "Latvian"), ("ln", "Lingala"),
        ("lt", "Lithuanian"), ("lb", "Luxembourgish"), ("mk", "Macedonian"), ("mg", "Malagasy"), ("ms", "Malay"),
        ("ml", "Malayalam"), ("mt", "Maltese"), ("mi", "Maori"), ("mr", "Marathi"), ("mn", "Mongolian"),
        ("my", "Myanmar"), ("ne", "Nepali"), ("no", "Norwegian"), ("nn", "Nynorsk"), ("oc", "Occitan"),
        ("ps", "Pashto"), ("fa", "Persian"), ("pl", "Polish"), ("pt", "Portuguese"), ("pa", "Punjabi"),
        ("ro", "Romanian"), ("ru", "Russian"), ("sa", "Sanskrit"), ("sr", "Serbian"), ("sn", "Shona"),
        ("sd", "Sindhi"), ("si", "Sinhala"), ("sk", "Slovak"), ("sl", "Slovenian"), ("so", "Somali"),
        ("es", "Spanish"), ("su", "Sundanese"), ("sw", "Swahili"), ("sv", "Swedish"), ("tl", "Tagalog"),
        ("tg", "Tajik"), ("ta", "Tamil"), ("tt", "Tatar"), ("te", "Telugu"), ("th", "Thai"),
        ("bo", "Tibetan"), ("tr", "Turkish"), ("tk", "Turkmen"), ("uk", "Ukrainian"), ("ur", "Urdu"),
        ("uz", "Uzbek"), ("vi", "Vietnamese"), ("cy", "Welsh"), ("yi", "Yiddish"), ("yo", "Yoruba"),
    ]
    // macOS language codes that whisper spells differently.
    private static let whisperCodeAliases = ["nb": "no", "jv": "jw", "fil": "tl"]

    /// English name of a whisper code, "Auto-detect" for auto, nil for a code whisper does not know.
    static func languageName(_ code: String) -> String? {
        code == "auto" ? "Auto-detect" : whisperLanguages.first { $0.code == code }?.label
    }

    /// Whisper codes for `preferred` locale identifiers ("pl-PL", "zh-Hans-CN"), in order, without duplicates.
    static func whisperCodes(forPreferred preferred: [String]) -> [String] {
        var out: [String] = []
        for id in preferred {
            guard let lang = Locale(identifier: id).language.languageCode?.identifier else { continue }
            let code = whisperCodeAliases[lang] ?? lang
            if code != "auto", languageName(code) != nil, !out.contains(code) { out.append(code) }
        }
        return out
    }

    /// Fresh-install default: the first preferred language whisper supports, otherwise auto.
    static func defaultLanguage(preferred: [String]) -> String {
        whisperCodes(forPreferred: preferred).first ?? "auto"
    }
    static var defaultLanguage: String { defaultLanguage(preferred: Locale.preferredLanguages) }

    /// The language to store at launch when none is stored yet, or nil to leave the setting alone.
    /// An install that already has history was dictating in the old hardcoded default, pl.
    static func languageToStoreAtLaunch(stored: String?, historyExists: Bool, preferred: [String]) -> String? {
        guard stored == nil else { return nil }
        return historyExists ? "pl" : defaultLanguage(preferred: preferred)
    }

    static func storeLanguageAtLaunchIfUnset() {
        let code = languageToStoreAtLaunch(
            stored: UserDefaults.standard.string(forKey: languageKey),
            historyExists: FileManager.default.fileExists(atPath: HistoryStore.defaultFileURL.path),
            preferred: Locale.preferredLanguages)
        if let code { UserDefaults.standard.set(code, forKey: languageKey) }
    }

    /// Auto-detect, then the preferred languages, then the rest alphabetically.
    static func languageChoices(preferred: [String]) -> [(code: String, label: String)] {
        let top = whisperCodes(forPreferred: preferred)
        return [("auto", "Auto-detect")]
            + top.map { code in (code, languageName(code) ?? code) }
            + whisperLanguages.filter { !top.contains($0.code) }
    }

    /// The shared choices, plus `current` when it is a code no longer offered, so a picker never shows blank.
    static func languageChoices(including current: String, preferred: [String] = Locale.preferredLanguages) -> [(code: String, label: String)] {
        let choices = languageChoices(preferred: preferred)
        return choices.contains { $0.code == current }
            ? choices
            : choices + [(current, current.uppercased())]
    }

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
    static var restoreClipboardAfterPaste: Bool {
        UserDefaults.standard.object(forKey: restoreClipboardAfterPasteKey) as? Bool ?? true
    }
    static var playSounds: Bool {
        UserDefaults.standard.object(forKey: playSoundsKey) as? Bool ?? true
    }
    static var hapticFeedback: Bool {
        UserDefaults.standard.object(forKey: hapticFeedbackKey) as? Bool ?? false
    }
    static var captureOnKeyDown: Bool {
        UserDefaults.standard.bool(forKey: captureOnKeyDownKey)
    }
    static var vadEnabled: Bool {
        UserDefaults.standard.object(forKey: vadEnabledKey) as? Bool ?? true
    }
    static var audioInputDevice: String {
        UserDefaults.standard.string(forKey: audioInputDeviceKey) ?? ""
    }
    /// 0 keeps history forever.
    static var historyRetentionDays: Int {
        UserDefaults.standard.integer(forKey: historyRetentionDaysKey)
    }
    static var inputDeviceToRestore: String? {
        UserDefaults.standard.string(forKey: inputDeviceToRestoreKey)
    }

    static func loadDictionaryRules() -> [DictionaryRule]? {
        guard let data = UserDefaults.standard.data(forKey: dictionaryRulesKey) else { return nil }
        return try? JSONDecoder().decode([DictionaryRule].self, from: data)
    }

    static func saveDictionaryRules(_ rules: [DictionaryRule]) {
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
