import SwiftUI

/// Compact pill shown floating above the active screen while a dictation is
/// in flight. The same view is reused for `.recording` and `.transcribing`
/// — content swaps from animated bars (driven by the controller's audio
/// level) to a spinner so the user gets visual continuity from press to
/// paste.
struct FloatingHUD: View {
    @ObservedObject var controller: DictationController
    // The panel hosting this view outlives Settings changes, so reload on rebind.
    @State private var cancelHint = FloatingHUD.cancelHint(for: Defaults.binding(for: .cancel))

    var body: some View {
        Button(action: { controller.toggle() }) {
            HStack(spacing: 10) {
                micBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text(stateLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.dsText)
                        .lineLimit(1)
                    if let cancelHint {
                        Text(cancelHint)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.dsText3)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                trailingIndicator
                    .frame(width: 26, height: 18)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(width: 240, height: 56)
            .panelStyle(fill: Color.dsPanel.opacity(0.92),
                        radius: 14,
                        stroke: Color.dsHairline)
            .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .onReceive(NotificationCenter.default.publisher(for: .shortcutBindingsChanged)) { _ in
            cancelHint = FloatingHUD.cancelHint(for: Defaults.binding(for: .cancel))
        }
    }

    /// Nil when the binding can't fire as a key-down shortcut, so the hint never promises a dead key.
    nonisolated static func cancelHint(for binding: ShortcutBinding) -> String? {
        guard !binding.isUnbound, !binding.isBareModifier else { return nil }
        return "\(binding.displayKeys.joined()) to cancel"
    }

    private var stateLabel: String {
        switch controller.state {
        case .recording:    return "Recording…"
        case .transcribing: return "Transcribing…"
        default:            return "Idle"
        }
    }

    @ViewBuilder
    private var micBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient.brand)
                .frame(width: 28, height: 28)
            Image(systemName: isRecording ? "mic.fill" : "waveform")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    @ViewBuilder
    private var trailingIndicator: some View {
        if isRecording {
            FloatingAudioBars(audioLevel: controller.audioLevel)
        } else {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.small)
                .tint(Color.dsCyan)
        }
    }

    private var isRecording: Bool {
        if case .recording = controller.state { return true }
        return false
    }
}

/// Three-bar visualizer driven by the published audio level. Falls back to a
/// gentle idle wobble when the level is at floor so the HUD never looks dead
/// during quiet moments.
struct FloatingAudioBars: View {
    // Observed here, not read by the parent, so 30 Hz updates re-render only the bars.
    @ObservedObject var audioLevel: AudioLevel

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05)) { context in
            Canvas { ctx, size in
                let date = context.date.timeIntervalSinceReferenceDate
                let bars = 3
                let barW: CGFloat = 3
                let gap: CGFloat = 3
                let totalW = CGFloat(bars) * barW + CGFloat(bars - 1) * gap
                let originX = (size.width - totalW) / 2
                let lvl = CGFloat(max(0.05, min(1, audioLevel.value)))
                for i in 0..<bars {
                    let phase = sin(date * 8 + Double(i) * 1.4) * 0.5 + 0.5
                    let jitter = 0.3 + 0.7 * CGFloat(phase)
                    let h = max(3, size.height * lvl * jitter)
                    let x = originX + CGFloat(i) * (barW + gap)
                    let y = (size.height - h) / 2
                    let rect = CGRect(x: x, y: y, width: barW, height: h)
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: 1.5),
                        with: .linearGradient(
                            Gradient(colors: [.dsViolet, .dsCyan]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: size.height))
                    )
                }
            }
        }
    }
}
