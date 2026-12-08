import SwiftUI

struct DashboardPanel: View {
    @EnvironmentObject var controller: DictationController
    @EnvironmentObject var router: Router
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var shortcuts: ShortcutBindings
    @EnvironmentObject private var downloader: ModelDownloader

    @State private var setup = SetupStatus.current()

    private var stats: WeeklyStats { StatsService.weekly(records: history.records) }
    private func spark(_ metric: StatsService.DailyMetric) -> [Double] {
        StatsService.dailyBuckets(records: history.records, metric: metric)
    }
    private var hasData: Bool { !history.records.isEmpty }
    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !setup.isComplete {
                setupCard
            }

            HeroCard(stats: stats, hasData: hasData, pttSymbol: pttSymbol)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                StatTile(label: "Sessions Recorded",
                         value: hasData ? "\(stats.sessions)" : "—",
                         delta: deltaText(stats.deltaSessions, "this week"),
                         deltaPositive: stats.deltaSessions >= 0,
                         spark: spark(.sessions))
                StatTile(label: "Words Dictated",
                         value: hasData ? formattedInt(stats.words) : "—",
                         delta: deltaText(stats.deltaWords, "this week"),
                         deltaPositive: stats.deltaWords >= 0,
                         spark: spark(.words))
                StatTile(label: "Words per Minute",
                         value: hasData && stats.wpm > 0 ? String(format: "%.1f", stats.wpm) : "—",
                         delta: Self.wpmDeltaText(stats.deltaWPM),
                         deltaPositive: stats.deltaWPM >= 0,
                         spark: spark(.wpm))
                StatTile(label: "Keystrokes Saved",
                         value: hasData ? formattedInt(stats.keystrokesSaved) : "—",
                         delta: deltaText(stats.deltaKeystrokes, "this week"),
                         deltaPositive: stats.deltaKeystrokes >= 0,
                         spark: spark(.keystrokes))
            }
            .padding(.top, 4)

            HStack(alignment: .top, spacing: 12) {
                recentTranscriptions
                    .frame(maxWidth: .infinity)
                quickActions
                    .frame(width: 280)
            }
            .padding(.top, 8)
        }
        // Grants are made in System Settings, so re-check whenever the user comes back.
        .onAppear { setup = SetupStatus.current() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            setup = SetupStatus.current()
        }
        .onChange(of: downloader.completedCount) { setup = SetupStatus.current() }
    }

    private var setupCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Finish setup")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Spacer()
                Button {
                    setup = SetupStatus.current()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11))
                        Text("Refresh")
                    }
                }
                .buttonStyle(.darkBordered)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            ForEach(setup.missing, id: \.self) { item in
                DSHairline()
                HStack(spacing: 12) {
                    Text(item.title)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.dsText)
                    Spacer()
                    Button("Open \(item.route.title)") { router.current = item.route }
                        .buttonStyle(.darkBordered)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .panelStyle(stroke: Color.dsAmber.opacity(0.4))
    }

    private var recentTranscriptions: some View {
        VStack(spacing: 0) {
            CardHeader(title: "Recent transcriptions", trailing: hasData ? "View all →" : nil) {
                router.current = .history
            }
            if !hasData {
                Text("No transcriptions yet — press \(pttSymbol) to start your first session.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
            } else {
                ForEach(Array(history.records.prefix(5))) { row in
                    DSHairline()
                    HStack(spacing: 12) {
                        Text(row.hhmm)
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.dsText3)
                            .frame(width: 48, alignment: .leading)
                        Text(row.displayText)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.dsText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.mmss)
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.dsText3)
                        IconButton(symbol: "doc.on.doc", label: "Copy transcript") {
                            copyToClipboard(row.displayText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
        .panelStyle()
    }

    private var quickActions: some View {
        VStack(spacing: 0) {
            CardHeader(title: "Quick actions")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                QACard(icon: "mic", title: "Start Recording", subtitle: "Hold \(pttSymbol)") {
                    controller.toggle()
                }
                QACard(icon: "doc", title: "Transcribe File", subtitle: "Audio or video") {
                    router.current = .transcribe
                }
                QACard(icon: "clock.arrow.circlepath", title: "Open History", subtitle: hasData ? "\(history.records.count) entries" : "Empty") {
                    router.current = .history
                }
                QACard(icon: "cpu", title: "Models", subtitle: "Local") {
                    router.current = .models
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
            .padding(.top, 4)
        }
        .panelStyle()
    }

    private func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func formattedInt(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func deltaText(_ delta: Int, _ suffix: String) -> String {
        delta == 0 ? "—" : "\(delta > 0 ? "+" : "")\(delta) \(suffix)"
    }

    /// A delta that formats as "+0.0"/"-0.0" reads as zero, so it is shown as no delta.
    static func wpmDeltaText(_ delta: Double) -> String {
        let text = String(format: "%+.1f", delta)
        return text == "+0.0" || text == "-0.0" ? "—" : text
    }
}

private struct HeroCard: View {
    let stats: WeeklyStats
    let hasData: Bool
    let pttSymbol: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.dsPanel)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [
                    Color.dsViolet.opacity(0.18),
                    Color.dsCyan.opacity(0.10),
                    Color.dsCyan.opacity(0.18)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))

            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("THIS WEEK")
                        .font(.system(size: 10, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(Color.white.opacity(0.6))
                    if hasData {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("You've saved")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(stats.timeSavedDisplay)
                                .font(.system(size: 22, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(LinearGradient.brandAccentText)
                            Text("with WhisperDictate")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        HStack(spacing: 12) {
                            Text("\(stats.words) words across \(stats.sessions) session\(stats.sessions == 1 ? "" : "s")")
                                .monospacedDigit()
                            if stats.deltaWords != 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: stats.deltaWords > 0 ? "arrow.up.right" : "arrow.down.right")
                                        .font(.system(size: 9, weight: .bold))
                                    Text("\(stats.deltaWords > 0 ? "+" : "")\(stats.deltaWords) vs last week")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(stats.deltaWords > 0 ? Color.dsEmerald : Color.dsRose)
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: 0xE8E8F0).opacity(0.7))
                    } else {
                        Text("No transcriptions yet — press \(pttSymbol) to start your first session")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.top, 2)
                    }
                }
                Spacer()
                HeroWaveform()
                    .frame(width: 220, height: 56)
                    .opacity(hasData ? 1 : 0.45)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.dsViolet.opacity(0.25), lineWidth: 1)
        )
    }
}

private struct HeroWaveform: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.22)) { context in
            Canvas { ctx, size in
                let bars = 32
                let barW: CGFloat = 3
                let gap: CGFloat = 3
                let totalW = CGFloat(bars) * barW + CGFloat(bars - 1) * gap
                let originX = (size.width - totalW) / 2
                let date = context.date.timeIntervalSinceReferenceDate
                for i in 0..<bars {
                    let phase = sin(date * 2.5 + Double(i) * 0.6) * 0.5 + 0.5
                    let h = 8 + CGFloat(phase) * 48
                    let x = originX + CGFloat(i) * (barW + gap)
                    let y = size.height - h
                    let rect = CGRect(x: x, y: y, width: barW, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                             with: .linearGradient(
                                Gradient(colors: [.dsViolet, .dsCyan]),
                                startPoint: CGPoint(x: 0, y: size.height),
                                endPoint: CGPoint(x: 0, y: 0)))
                }
            }
        }
    }
}

private struct StatTile: View {
    let label: String
    let value: String
    let delta: String
    let deltaPositive: Bool
    let spark: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.dsText3)
                Text(value)
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText)
                    .padding(.top, 2)
                HStack(spacing: 3) {
                    if delta != "—" {
                        Image(systemName: deltaPositive ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    Text(delta)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(delta == "—" ? Color.dsText3 : deltaPositive ? Color.dsEmerald : Color.dsRose)
            }
            .padding([.horizontal, .top], 14)
            .padding(.bottom, 8)

            Sparkline(data: spark)
                .frame(height: 28)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panelStyle(radius: 10)
    }
}

private struct Sparkline: View {
    let data: [Double]

    var body: some View {
        GeometryReader { geo in
            // Empty data → subtle dashed baseline so the tile doesn't render as
            // a misleading flat line at zero.
            if data.isEmpty || (data.max() ?? 0) == 0 {
                Path { p in
                    let y = geo.size.height - 1
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
                .stroke(Color.dsHairline,
                        style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            } else {
                let max = data.max() ?? 1
                let min = data.min() ?? 0
                let range = max - min == 0 ? 1 : max - min
                let count = data.count > 1 ? data.count - 1 : 1
                let step = geo.size.width / CGFloat(count)

                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: geo.size.height))
                        for (i, v) in data.enumerated() {
                            let x = CGFloat(i) * step
                            let y = geo.size.height - CGFloat((v - min) / range) * geo.size.height
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(
                        colors: [Color.dsViolet.opacity(0.25), Color.dsCyan.opacity(0)],
                        startPoint: .top, endPoint: .bottom))

                    Path { path in
                        for (i, v) in data.enumerated() {
                            let x = CGFloat(i) * step
                            let y = geo.size.height - CGFloat((v - min) / range) * geo.size.height
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(LinearGradient.brand, lineWidth: 1.5)
                }
                .opacity(0.6)
            }
        }
    }
}

private struct QACard: View {
    let icon: String
    let title: String
    let subtitle: String
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.dsViolet.opacity(0.12))
                        .frame(width: 26, height: 26)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.dsAccentLilac)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.dsText3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.white.opacity(hovering ? 0.04 : 0.01))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.dsHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
