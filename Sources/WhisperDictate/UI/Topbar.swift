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

            Spacer(minLength: 0)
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

}
