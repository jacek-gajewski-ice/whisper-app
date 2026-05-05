import SwiftUI

struct PermissionsPanel: View {
    @State private var refresh: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient.brandSoft)
                        .frame(width: 56, height: 56)
                    Image(systemName: "shield")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.dsAccentLilac)
                }
                Text("App Permissions")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Grant the access WhisperDictate needs to capture and paste your dictation.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)

            VStack(spacing: 0) {
                permRow(
                    symbol: "keyboard",
                    title: "Keyboard Shortcut",
                    sub: "Required for ⌥-to-dictate hotkey",
                    status: Permissions.inputMonitoringGranted ? .granted : .pending,
                    cta: Permissions.inputMonitoringGranted ? nil : "Open Settings",
                    onCta: { SystemSettings.openPrivacyPane(.inputMonitoring) }
                )
                DSHairline()
                permRow(
                    symbol: "mic",
                    title: "Microphone",
                    sub: "Capture audio for live transcription",
                    status: Permissions.micGranted ? .granted : .pending,
                    cta: Permissions.micGranted ? nil : "Open Settings",
                    onCta: {
                        Permissions.requestMicrophone { _ in refresh += 1 }
                        SystemSettings.openPrivacyPane(.microphone)
                    }
                )
                DSHairline()
                permRow(
                    symbol: "eye",
                    title: "Accessibility",
                    sub: "Paste transcribed text into any app",
                    status: Permissions.accessibilityGranted ? .granted : .pending,
                    cta: Permissions.accessibilityGranted ? nil : "Open Settings",
                    onCta: {
                        Permissions.requestAccessibility()
                        SystemSettings.openPrivacyPane(.accessibility)
                    }
                )
            }
            .panelStyle()
            .id(refresh)

            HStack {
                Spacer()
                Button("Request All Permissions") {
                    Permissions.requestMicrophone { _ in }
                    _ = Permissions.requestInputMonitoring()
                    _ = Permissions.requestAccessibility()
                    refresh += 1
                }
                .buttonStyle(.brand)
                Button {
                    refresh += 1
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11))
                        Text("Refresh")
                    }
                }
                .buttonStyle(.darkBordered)
                Spacer()
            }
            .padding(.top, 18)
        }
    }

    @ViewBuilder
    private func permRow(symbol: String, title: String, sub: String, status: StatusKind, cta: String?, onCta: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 36, height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.dsHairline, lineWidth: 1)
                    )
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.dsText2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            Spacer()
            StatusPill(kind: status)
            if let cta {
                Button(cta) { onCta() }
                    .buttonStyle(.darkBordered)
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
