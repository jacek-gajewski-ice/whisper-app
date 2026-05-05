import SwiftUI

/// Design tokens lifted verbatim from `voiceink-redesign/WhisperDictate.html` `:root`.
/// Hex values are the source of truth — touch this file when the mockup changes.
extension Color {
    static let dsBg          = Color(hex: 0x0A0A0F)
    static let dsBgDeep      = Color(hex: 0x050509)
    static let dsSidebarBg   = Color(hex: 0x0C0C13)
    static let dsPanel       = Color(hex: 0x11111A)
    static let dsPanel2      = Color(hex: 0x15151F)
    static let dsHairline    = Color(hex: 0x1F1F2A)
    static let dsHairlineSoft = Color(hex: 0x16161F)
    static let dsText        = Color(hex: 0xE8E8F0)
    static let dsText2       = Color(hex: 0x9A9AAB)
    static let dsText3       = Color(hex: 0x61616F)
    static let dsViolet      = Color(hex: 0x7C5CFF)
    static let dsCyan        = Color(hex: 0x22D3EE)
    static let dsEmerald     = Color(hex: 0x34D399)
    static let dsAmber       = Color(hex: 0xFBBF24)
    static let dsRose        = Color(hex: 0xFB7185)
    static let dsGold        = Color(hex: 0xE6B450)
    static let dsAccentLilac = Color(hex: 0xC4B5FD)
    static let dsAccentSky   = Color(hex: 0x67E8F9)
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8)  & 0xFF) / 255.0
        let b = Double( hex        & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
