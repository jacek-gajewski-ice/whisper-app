import SwiftUI

struct AudioInputPanel: View {
    @EnvironmentObject var deviceCatalog: AudioDeviceCatalog
    @AppStorage(Defaults.audioInputDeviceKey) private var selectedUID: String = ""

    /// "System" mode = follow whatever macOS has set; persisted UID is empty.
    /// "Custom" mode = pin the persisted UID for the duration of each recording.
    private var mode: String { selectedUID.isEmpty ? "System" : "Custom" }

    private let modes: [(id: String, name: String, sub: String, icon: String)] = [
        ("System", "System Default", "Follow whatever macOS has set right now.", "speaker.wave.2"),
        ("Custom", "Custom Device",  "Pin one device. Best for podcast mics.",   "mic"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Audio Input")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Choose how WhisperDictate selects your microphone.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                ForEach(modes, id: \.id) { m in
                    ModeTile(name: m.name, sub: m.sub, icon: m.icon, selected: mode == m.id) {
                        if m.id == "System" {
                            selectedUID = ""
                        } else if selectedUID.isEmpty,
                                  let first = deviceCatalog.devices.first {
                            selectedUID = first.id
                        }
                    }
                }
            }

            HStack {
                Text("Available Devices")
                    .dsSmallCaps()
                Spacer()
                Button {
                    deviceCatalog.refresh()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11))
                        Text("Refresh")
                    }
                }
                .buttonStyle(.darkBordered)
            }
            .padding(.top, 4)

            if deviceCatalog.devices.isEmpty {
                Text("No input devices detected.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .panelStyle()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(deviceCatalog.devices.enumerated()), id: \.element.id) { i, d in
                        DeviceRow(device: d, active: mode == "Custom" && selectedUID == d.id) {
                            selectedUID = d.id
                        }
                        if i < deviceCatalog.devices.count - 1 { DSHairline() }
                    }
                }
                .panelStyle()
            }
        }
    }
}

private struct ModeTile: View {
    let name: String
    let sub: String
    let icon: String
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? AnyShapeStyle(LinearGradient.brandSoft) : AnyShapeStyle(Color.white.opacity(0.05)))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(selected ? Color.dsAccentLilac : Color.dsText2)
                }
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.dsPanel)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        selected ? AnyShapeStyle(LinearGradient.brand) : AnyShapeStyle(Color.dsHairline),
                        lineWidth: selected ? 1.5 : 1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct DeviceRow: View {
    let device: AudioInputDevice
    let active: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(active ? Color.dsViolet : Color.dsText3, lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                    if active {
                        Circle()
                            .fill(LinearGradient.brand)
                            .frame(width: 8, height: 8)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.dsText)
                    Text(device.meta)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.dsText3)
                }
                Spacer()
                if active { ActivePill() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .buttonStyle(.plain)
    }
}
