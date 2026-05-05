import SwiftUI

struct EnhancementPanel: View {
    @AppStorage(Defaults.enhanceTranscriptionKey) private var enhance: Bool = false
    @State private var style: String = "Email"

    private let styles = ["Email", "Slack", "Code comment", "Verbatim"]

    private let examples: [String: String] = [
        "Email":         "Hi team — pushing the release window to next Tuesday so QA has time to verify the playback fixes. Let me know if that's an issue. Thanks.",
        "Slack":         "heads up: pushing release to next tues — QA needs time on the playback fixes 🙏",
        "Code comment":  "// Release pushed to next Tuesday: QA needs time to verify the playback fixes.",
        "Verbatim":      "Let's push the release window to next Tuesday so QA has time to verify the playback fixes.",
    ]

    private let originalText = "let's push the release window to next tuesday so q a has time to verify the playback fixes umm and run the regression suite end to end"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Enhancement")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("AI post-processing rewrites raw transcripts in the tone you choose.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enhance grammar & punctuation")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.dsText)
                    Text("Runs locally after each transcription completes")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.dsText3)
                }
                Spacer()
                DSToggle(isOn: $enhance)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .panelStyle()

            HStack(spacing: 1) {
                splitColumn(title: "ORIGINAL", body: originalText, primary: false)
                splitColumn(
                    title: "ENHANCED · \(style)",
                    body: examples[style] ?? "",
                    primary: true,
                    icon: "sparkles"
                )
            }
            .background(Color.dsHairline)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.dsHairline, lineWidth: 1)
            )

            HStack(spacing: 6) {
                ForEach(styles, id: \.self) { s in
                    DSChip(label: s, active: style == s) { style = s }
                }
            }
            .padding(.top, 12)
        }
    }

    private func splitColumn(title: String, body: String, primary: Bool, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10))
                }
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .tracking(1.0)
            }
            .foregroundStyle(Color.dsText3)

            Text(body)
                .font(.system(size: 12))
                .lineSpacing(4)
                .foregroundStyle(primary ? Color.dsText : Color.dsText2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        .background(Color.dsPanel)
    }
}
