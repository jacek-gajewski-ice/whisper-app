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

    private func restorePreviousInput() {
        if let prev = previousDefaultInput {
            CoreAudioInputSwitcher.setDefaultInput(prev)
            previousDefaultInput = nil
        }
    }
}
