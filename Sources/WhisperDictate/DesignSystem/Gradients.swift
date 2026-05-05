import SwiftUI

extension LinearGradient {
    /// 135° violet → cyan. Matches `var(--grad)` in the mockup CSS.
    static let brand = LinearGradient(
        colors: [.dsViolet, .dsCyan],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// 135° same hues at 18% alpha for tinted backgrounds.
    static let brandSoft = LinearGradient(
        colors: [.dsViolet.opacity(0.18), .dsCyan.opacity(0.18)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Title accent — softer pastel pair used in the hero header.
    static let brandAccentText = LinearGradient(
        colors: [.dsAccentLilac, .dsAccentSky],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
