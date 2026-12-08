import SwiftUI

/// Primary gradient button — `.btn-primary` in the mockup.
struct BrandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .frame(minHeight: 28)
            .background(LinearGradient.brand)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: Color.dsViolet.opacity(0.25), radius: 12, y: 4)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Secondary outlined button — `.btn` in the mockup.
struct BorderedDarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.dsText)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color.white.opacity(configuration.isPressed ? 0.07 : 0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.dsHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brand: BrandButtonStyle { .init() }
}
extension ButtonStyle where Self == BorderedDarkButtonStyle {
    static var darkBordered: BorderedDarkButtonStyle { .init() }
}

/// Compact 24×24 square icon button — `.icon-btn` in the mockup.
struct IconButton: View {
    let symbol: String
    // Spoken by VoiceOver and shown as the tooltip; the symbol alone says nothing.
    let label: String
    var danger: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 24)
                .foregroundStyle(danger ? Color.dsRose : Color.dsText2)
                .background(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Toggle styled to match the gradient violet pill switch in the mockup.
struct DSToggle: View {
    // The row title next to the switch; a bare Button would be read as an unnamed button.
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Color.dsViolet : Color.white.opacity(0.08))
                    .frame(width: 36, height: 20)
                Circle()
                    .fill(.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                    .padding(.horizontal, 2)
            }
            .animation(.easeInOut(duration: 0.18), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Filter chip — `.chip` in the mockup.
struct DSChip: View {
    let label: String
    var active: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? .white : Color.dsText2)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    Group {
                        if active {
                            LinearGradient.brand
                        } else {
                            Color.white.opacity(0.03)
                        }
                    }
                )
                .overlay(
                    Capsule().strokeBorder(active ? .clear : Color.dsHairline, lineWidth: 1)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Keyboard-cap rendering — used in the shortcut pill.
struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.dsText)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

struct ShortcutPill: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys.indices, id: \.self) { i in
                KeyCap(label: keys[i])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.04))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.dsHairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
