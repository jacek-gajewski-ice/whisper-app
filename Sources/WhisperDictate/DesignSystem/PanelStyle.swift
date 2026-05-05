import SwiftUI

/// Panel chrome: dark fill + 1 pt hairline border + 8 pt corner radius.
struct PanelStyle: ViewModifier {
    var fill: Color = .dsPanel
    var radius: CGFloat = 8
    var stroke: Color = .dsHairline

    func body(content: Content) -> some View {
        content
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 1)
            )
    }
}

extension View {
    func panelStyle(fill: Color = .dsPanel,
                    radius: CGFloat = 8,
                    stroke: Color = .dsHairline) -> some View {
        modifier(PanelStyle(fill: fill, radius: radius, stroke: stroke))
    }
}

/// Section header used inside `panel`s.
struct CardHeader: View {
    let title: String
    var trailing: String? = nil
    var trailingAction: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(DSFont.ui(13, weight: .semibold))
                .foregroundStyle(Color.dsText)
            Spacer()
            if let trailing {
                Button(action: { trailingAction?() }) {
                    Text(trailing)
                        .font(DSFont.ui(11))
                        .foregroundStyle(Color.dsText2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

/// Hairline divider tinted to match `--hairline-soft`.
struct DSHairline: View {
    var body: some View {
        Rectangle()
            .fill(Color.dsHairlineSoft)
            .frame(height: 1)
    }
}
