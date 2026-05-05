import Foundation
import AVFoundation
import CoreAudio
import AppKit

/// Real macOS audio input devices. Enumerated via Core Audio (AVCaptureDevice's
/// discovery session is iOS-flavored and unreliable on macOS for non-default
/// devices). We also build a friendly metadata string per device for the UI.
struct AudioInputDevice: Identifiable, Hashable {
    let id: String     // device UID (stable across reboots, handed back as Defaults.audioInputDevice)
    let name: String
    let transport: String
    let sampleRate: Int
    let channels: Int

    var meta: String {
        "\(transport) · \(sampleRate / 1000) kHz · \(channels) ch"
    }
}

@MainActor
final class AudioDeviceCatalog: ObservableObject {
    @Published private(set) var devices: [AudioInputDevice] = []

    private let log = Log.category("AudioDevices")

    init() {
        refresh()
        installListener()
    }

    func refresh() {
        devices = Self.enumerate()
    }

    /// Catalog is owned by the App scene for the process lifetime, so we
    /// don't bother with explicit listener teardown. macOS reclaims on exit.
    private func installListener() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        if status != noErr {
            log.error("device listener failed: \(status)")
        }
    }

    private static func enumerate() -> [AudioInputDevice] {
        var size: UInt32 = 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        guard status == noErr, size > 0 else { return [] }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        guard status == noErr else { return [] }

        return ids.compactMap { id in
            guard hasInputStreams(id) else { return nil }
            guard let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) else { return nil }
            let name = stringProperty(id, selector: kAudioObjectPropertyName) ?? "Unknown"
            let transport = transportLabel(id)
            let sampleRate = Int(nominalSampleRate(id))
            let channels = inputChannelCount(id)
            return AudioInputDevice(id: uid, name: name, transport: transport,
                                     sampleRate: sampleRate, channels: channels)
        }
        .sorted { $0.name < $1.name }
    }

    private static func hasInputStreams(_ id: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        return status == noErr && size > 0
    }

    private static func stringProperty(_ id: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value)
        guard status == noErr, let cf = value?.takeRetainedValue() else { return nil }
        return cf as String
    }

    private static func nominalSampleRate(_ id: AudioObjectID) -> Float64 {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Float64>.size)
        var rate: Float64 = 0
        let status = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &rate)
        return status == noErr ? rate : 0
    }

    private static func inputChannelCount(_ id: AudioObjectID) -> Int {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Int(size))
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, buffer) == noErr else { return 0 }
        let listPtr = buffer.withMemoryRebound(to: AudioBufferList.self, capacity: 1) { $0 }
        let bufferList = UnsafeMutableAudioBufferListPointer(listPtr)
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func transportLabel(_ id: AudioObjectID) -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var raw: UInt32 = 0
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &raw) == noErr else { return "Unknown" }
        switch raw {
        case kAudioDeviceTransportTypeBuiltIn:    return "Built-in"
        case kAudioDeviceTransportTypeAggregate:  return "Aggregate"
        case kAudioDeviceTransportTypeVirtual:    return "Virtual"
        case kAudioDeviceTransportTypePCI:        return "PCI"
        case kAudioDeviceTransportTypeUSB:        return "USB"
        case kAudioDeviceTransportTypeFireWire:   return "FireWire"
        case kAudioDeviceTransportTypeBluetooth:  return "Bluetooth"
        case kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth LE"
        case kAudioDeviceTransportTypeHDMI:       return "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: return "DisplayPort"
        case kAudioDeviceTransportTypeAirPlay:    return "AirPlay"
        case kAudioDeviceTransportTypeAVB:        return "AVB"
        case kAudioDeviceTransportTypeThunderbolt: return "Thunderbolt"
        case kAudioDeviceTransportTypeContinuityCaptureWired: return "Continuity"
        case kAudioDeviceTransportTypeContinuityCaptureWireless: return "Continuity"
        default: return "Unknown"
        }
    }
}
