import SwiftUI

/// Footer card that lives at the bottom of the sidebar. Mirrors `.hud` from the
/// mockup: idle copy + animated 3-bar visualizer + MM:SS timer while recording.
struct SidebarRecordingHUD: View {
    @ObservedObject var controller: DictationController
    @EnvironmentObject private var shortcuts: ShortcutBindings

    var body: some View {
        Button(action: { controller.toggle() }) {
            HStack(spacing: 9) {
                micBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.dsText2)
                        .lineLimit(1)
                    timeLabel
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(isRecording ? Color.dsCyan : Color.dsText3)
                }
                Spacer(minLength: 4)
                if isRecording {
                    AnimatedBars()
                        .frame(width: 14, height: 14)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .background(
                ZStack {
                    if isRecording {
                        LinearGradient.brandSoft
                    } else {
                        Color.white.opacity(0.03)
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isRecording ? Color.dsViolet.opacity(0.4) : Color.dsHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var isRecording: Bool {
        if case .recording = controller.state { return true }
        return false
    }

    private var label: String {
        switch controller.state {
        case .idle, .error:  return "Press \(pttSymbol) to dictate"
        case .recording:     return "Recording…"
        case .transcribing:  return "Transcribing…"
        }
    }

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }

    @ViewBuilder
    private var timeLabel: some View {
        if isRecording, let start = controller.recordingStart {
            TimelineView(.periodic(from: start, by: 1)) { context in
                Text(TimelineHelper.format(elapsedSince: start, now: context.date))
            }
        } else {
            switch controller.state {
            case .transcribing: Text("Working")
            default:            Text("Idle")
            }
        }
    }

    @ViewBuilder
    private var micBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isRecording ? AnyShapeStyle(LinearGradient.brand) : AnyShapeStyle(Color.white.opacity(0.06)))
                .frame(width: 28, height: 28)
            Image(systemName: isRecording ? "mic.fill" : "mic")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isRecording ? .white : Color.dsText2)
        }
    }
}

/// MM:SS of `now - start`; the sidebar's one-second `TimelineView` supplies `now`.
struct TimelineHelper {
    static func format(elapsedSince start: Date, now: Date) -> String {
        let secs = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d", secs / 60, secs % 60)
    }
}

private struct AnimatedBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.13)) { context in
            Canvas { ctx, size in
                let date = context.date.timeIntervalSinceReferenceDate
                let bars = 3
                let barW: CGFloat = 2
                let gap: CGFloat = 2
                let totalW = CGFloat(bars) * barW + CGFloat(bars - 1) * gap
                let originX = (size.width - totalW) / 2
                for i in 0..<bars {
                    // Per-bar pseudo-random height in [4, 13].
                    let phase = sin(date * 6 + Double(i) * 1.7) * 0.5 + 0.5
                    let h = 4 + CGFloat(phase) * 9
                    let x = originX + CGFloat(i) * (barW + gap)
                    let y = size.height - h
                    let rect = CGRect(x: x, y: y, width: barW, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1),
                             with: .linearGradient(
                                Gradient(colors: [.dsViolet, .dsCyan]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
        }
    }
}
