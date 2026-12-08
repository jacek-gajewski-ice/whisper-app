import Foundation

/// What a fresh install still lacks before dictation works end to end.
struct SetupStatus: Equatable {
    enum Item: CaseIterable {
        case microphone, inputMonitoring, accessibility, model, whisperCli

        var title: String {
            switch self {
            case .microphone:      return "Allow microphone access"
            case .inputMonitoring: return "Allow Input Monitoring for the dictation shortcut"
            case .accessibility:   return "Allow Accessibility to paste into other apps"
            case .model:           return "Download a speech model"
            case .whisperCli:      return "whisper-cli was not found"
            }
        }

        // whisper-cli is fixed with the override in Settings, so it does not go to AI Models.
        var route: Route {
            switch self {
            case .microphone, .inputMonitoring, .accessibility: return .permissions
            case .model:      return .models
            case .whisperCli: return .settings
            }
        }
    }

    var micGranted: Bool
    var inputMonitoringGranted: Bool
    var accessibilityGranted: Bool
    var modelInstalled: Bool
    var whisperCliFound: Bool

    var missing: [Item] {
        Item.allCases.filter { item in
            switch item {
            case .microphone:      return !micGranted
            case .inputMonitoring: return !inputMonitoringGranted
            case .accessibility:   return !accessibilityGranted
            case .model:           return !modelInstalled
            case .whisperCli:      return !whisperCliFound
            }
        }
    }

    var isComplete: Bool { missing.isEmpty }

    /// Why a recording would end in a failed transcription, or nil when it can go ahead.
    func dictationBlocker(modelPath: String, whisperCliPath: String) -> String? {
        if !modelInstalled {
            return "No complete speech model at \(modelPath). Download one in WhisperDictate → AI Models."
        }
        if !whisperCliFound {
            return "whisper-cli not found at \(whisperCliPath). Set its path in WhisperDictate → Settings → whisper-cli override."
        }
        return nil
    }

    /// A model counts only when the file exists and is not a truncated catalog download.
    static func isModelInstalled(exists: Bool, filename: String, sizeBytes: Int64) -> Bool {
        exists && !ModelRegistry.isIncomplete(filename: filename, sizeBytes: sizeBytes)
    }

    static func current() -> SetupStatus {
        let modelPath = Defaults.modelPath
        let attrs = try? FileManager.default.attributesOfItem(atPath: modelPath)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return SetupStatus(
            micGranted: Permissions.micGranted,
            inputMonitoringGranted: Permissions.inputMonitoringGranted,
            accessibilityGranted: Permissions.accessibilityGranted,
            modelInstalled: isModelInstalled(exists: attrs != nil,
                                             filename: URL(fileURLWithPath: modelPath).lastPathComponent,
                                             sizeBytes: size),
            whisperCliFound: FileManager.default.isExecutableFile(atPath: Defaults.whisperCliPath)
        )
    }
}
