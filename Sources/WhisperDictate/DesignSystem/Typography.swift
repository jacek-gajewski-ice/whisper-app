import SwiftUI

/// Typography helpers. The mockup pulls Inter from Google Fonts; without an
/// app-bundled font asset we fall back to the system font with the same weight
/// scale so the visual hierarchy is preserved.
enum DSFont {
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// 10 pt uppercase letter-spaced label (matches `.label` and `.field-label`).
    static let smallCaps = Font.system(size: 10, weight: .medium, design: .default)
}

extension Text {
    func dsSmallCaps(_ color: Color = .dsText3) -> some View {
        self.font(DSFont.smallCaps)
            .tracking(1.0)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }

    /// `tab-num` from the mockup — tabular numerals for stable column widths.
    func dsTabularNumerals() -> Text {
        self.monospacedDigit()
    }
}
