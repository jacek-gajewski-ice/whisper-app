import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var router: Router
    @EnvironmentObject var controller: DictationController

    var body: some View {
        VStack(spacing: 0) {
            brandHeader
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 18)

            navList
                .padding(.horizontal, 10)
                .padding(.bottom, 8)

            Spacer(minLength: 0)

            DSHairline()
            SidebarRecordingHUD(controller: controller)
                .padding(12)
        }
        .frame(width: 220)
        .background(Color.dsSidebarBg)
        .overlay(
            Rectangle()
                .fill(Color.dsHairline)
                .frame(width: 1),
            alignment: .trailing
        )
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient.brand)
                    .frame(width: 26, height: 26)
                Image(systemName: "waveform")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("WhisperDictate")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                HStack(spacing: 5) {
                    PulseDot()
                    Text(Sidebar.statusLabel(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String))
                        .font(.system(size: 10))
                        .foregroundStyle(Color.dsText3)
                }
            }
            Spacer()
        }
    }

    /// Unassembled builds (`swift run`, tests) have no bundle version, so the label drops it.
    nonisolated static func statusLabel(version: String?) -> String {
        guard let version, !version.isEmpty else { return "Ready" }
        return "Ready · v\(version)"
    }

    private var navList: some View {
        VStack(alignment: .leading, spacing: 1) {
            sectionLabel("Workspace")
            ForEach([Route.dashboard, .transcribe, .history, .models, .enhancement, .aiProviders]) { r in
                NavRow(route: r)
            }

            sectionLabel("Configuration")
            ForEach([Route.permissions, .audio, .dictionary, .settings]) { r in
                NavRow(route: r)
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .tracking(1.0)
            .textCase(.uppercase)
            .foregroundStyle(Color.dsText3)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }
}

private struct NavRow: View {
    let route: Route

    @EnvironmentObject var router: Router
    @State private var hovering = false

    private var isActive: Bool { router.current == route }

    var body: some View {
        Button(action: { router.current = route }) {
            HStack(spacing: 11) {
                Image(systemName: route.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16)
                Text(route.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var foregroundColor: Color {
        if isActive { return .white }
        return hovering ? Color.dsText : Color.dsText2
    }

    @ViewBuilder
    private var background: some View {
        if isActive {
            LinearGradient.brand
        } else if hovering {
            Color.white.opacity(0.03)
        } else {
            Color.clear
        }
    }
}

/// Pulsing emerald status dot.
private struct PulseDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.dsEmerald.opacity(0.4))
                .frame(width: 12, height: 12)
                .scaleEffect(pulse ? 1.7 : 0.8)
                .opacity(pulse ? 0 : 0.5)
            Circle()
                .fill(Color.dsEmerald)
                .frame(width: 6, height: 6)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}
