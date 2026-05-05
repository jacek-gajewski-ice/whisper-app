import SwiftUI

struct Topbar: View {
    @EnvironmentObject var router: Router

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(router.current.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.dsText)
                    HStack(spacing: 6) {
                        Text("WhisperDictate")
                        Text("/").foregroundStyle(Color(hex: 0x2C2C38))
                        Text(router.current.title)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
                }
            }
            .frame(minWidth: 200, alignment: .leading)

            Spacer(minLength: 0)

            commandPalettePill
                .frame(maxWidth: 320)

            Spacer(minLength: 0)

            // Right-hand spacer to keep the palette visually centered.
            Color.clear.frame(width: 200, height: 1)
        }
        .padding(.horizontal, 24)
        .frame(height: 56)
        .overlay(
            Rectangle()
                .fill(Color.dsHairline)
                .frame(height: 1),
            alignment: .bottom
        )
    }

    private var commandPalettePill: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(Color.dsText3)
            Text("Search or jump to…")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText3)
            Spacer()
            Text("⌘K")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Color.dsText2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color.white.opacity(0.025))
        .overlay(
            Capsule().strokeBorder(Color.dsHairline, lineWidth: 1)
        )
        .clipShape(Capsule())
    }

}
