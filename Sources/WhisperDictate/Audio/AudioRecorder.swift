import Foundation
import AVFoundation

enum AudioRecorderError: LocalizedError {
    case prepareFailed
    case startFailed

    var errorDescription: String? {
        switch self {
        case .prepareFailed:
            return "Audio recorder could not prepare. Check Microphone permission and that an input device is available."
        case .startFailed:
            return "Audio recorder refused to start recording."
        }
    }
}

final class AudioRecorder {
    private var recorder: AVAudioRecorder?
    private var previousDefaultInput: AudioObjectID?
    private let log = Log.category("Audio")

    /// Optionally pin the system default input to `deviceUID` for the duration
    /// of the recording. Passing nil (or an unknown UID) leaves the system
    /// default alone — same behaviour as before this argument existed.
    func start(writingTo url: URL, deviceUID: String? = nil) throws {
        try? FileManager.default.removeItem(at: url)

        if let uid = deviceUID, !uid.isEmpty,
           let target = CoreAudioInputSwitcher.deviceID(forUID: uid) {
            previousDefaultInput = CoreAudioInputSwitcher.currentDefaultInput
            if previousDefaultInput != target {
                // Persisted so the next launch can put it back if we quit or crash mid-recording.
                if let prev = previousDefaultInput, let prevUID = CoreAudioInputSwitcher.uid(forDevice: prev) {
                    UserDefaults.standard.set(prevUID, forKey: Defaults.inputDeviceToRestoreKey)
                }
                CoreAudioInputSwitcher.setDefaultInput(target)
            } else {
                previousDefaultInput = nil   // nothing to restore
            }
        }

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let r: AVAudioRecorder
        do {
            r = try AVAudioRecorder(url: url, settings: settings)
        } catch {
            let ns = error as NSError
            log.error("AVAudioRecorder init failed: \(ns.domain, privacy: .public) \(ns.code) \(ns.localizedDescription, privacy: .public)")
            restorePreviousInput()
            throw error
        }

        guard r.prepareToRecord() else {
            log.error("prepareToRecord returned false")
            restorePreviousInput()
            throw AudioRecorderError.prepareFailed
        }
        r.isMeteringEnabled = true
        guard r.record() else {
            log.error("record() returned false")
            restorePreviousInput()
            throw AudioRecorderError.startFailed
        }

        recorder = r
        log.info("recording -> \(url.path, privacy: .public)")
    }

    func stop() {
        recorder?.stop()
        recorder = nil
        restorePreviousInput()
    }

    /// Current input level normalized to 0…1. Returns 0 when not recording.
    /// Maps `averagePower` (in dB) through a -50…0 → 0…1 curve. -160 dB
    /// (the AVFoundation "silence" sentinel) clamps to 0.
    func currentPower() -> Float {
        guard let recorder, recorder.isRecording else { return 0 }
        recorder.updateMeters()
        let db = recorder.averagePower(forChannel: 0)
        return Self.normalizePower(db: db)
    }

    static func normalizePower(db: Float) -> Float {
        let normalized = (db + 50) / 50
        return max(0, min(1, normalized))
    }

    private func restorePreviousInput() {
        if let prev = previousDefaultInput {
            CoreAudioInputSwitcher.setDefaultInput(prev)
            previousDefaultInput = nil
            UserDefaults.standard.removeObject(forKey: Defaults.inputDeviceToRestoreKey)
        }
    }

    /// Puts back a default input that a previous run switched away from and never restored.
    static func restoreInputLeftByPreviousRun() {
        guard let uid = Defaults.inputDeviceToRestore else { return }
        if let id = CoreAudioInputSwitcher.deviceID(forUID: uid) {
            CoreAudioInputSwitcher.setDefaultInput(id)
        }
        UserDefaults.standard.removeObject(forKey: Defaults.inputDeviceToRestoreKey)
    }
}
