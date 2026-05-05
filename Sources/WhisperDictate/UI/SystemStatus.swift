import Foundation
import AppKit

/// Snapshot of everything that affects whether dictation will actually work.
/// `Dashboard` and `SetupGuide` views call `current()` to render the per-row state.
struct SystemStatus {
    let whisperCliPath: String
    let whisperCliExists: Bool
    let modelPath: String
    let modelExists: Bool
    let modelSizeBytes: Int64?
    let micGranted: Bool
    let inputMonitoringGranted: Bool
    let axGranted: Bool
    let signingIdentity: String

    var allReady: Bool {
        whisperCliExists && modelExists && micGranted && inputMonitoringGranted && axGranted
    }

    var formattedModelSize: String {
        guard let bytes = modelSizeBytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func current() -> SystemStatus {
        let cli = Defaults.whisperCliPath
        let model = Defaults.modelPath
        let modelSize = (try? FileManager.default.attributesOfItem(atPath: model)[.size] as? NSNumber)?.int64Value

        return SystemStatus(
            whisperCliPath: cli,
            whisperCliExists: FileManager.default.fileExists(atPath: cli),
            modelPath: model,
            modelExists: FileManager.default.fileExists(atPath: model),
            modelSizeBytes: modelSize,
            micGranted: Permissions.micGranted,
            inputMonitoringGranted: Permissions.inputMonitoringGranted,
            axGranted: Permissions.accessibilityGranted,
            signingIdentity: cachedSigningIdentity
        )
    }

    /// `codesign -dvv` is a fork+exec; the result is invariant for the bundle's
    /// lifetime, so cache once. `static let` is dispatch-once thread-safe.
    private static let cachedSigningIdentity: String = detectSigningIdentity()

    private static func detectSigningIdentity() -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["-dvv", Bundle.main.bundlePath]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do { try proc.run() } catch { return "unknown" }
        proc.waitUntilExit()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if output.contains("WhisperDictate Local Sign") { return "Self-signed (stable)" }
        if output.contains("Authority=") { return "Signed (other)" }
        return "Ad-hoc"
    }
}
