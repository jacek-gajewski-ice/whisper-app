import SwiftUI

enum StatusKind {
    case granted
    case pending
    case denied

    var label: String {
        switch self {
        case .granted: return "Granted"
        case .pending: return "Pending"
        case .denied:  return "Denied"
        }
    }
    var tint: Color {
        switch self {
        case .granted: return .dsEmerald
        case .pending: return .dsAmber
        case .denied:  return .dsRose
        }
    }
    var symbol: String? {
        switch self {
        case .granted: return "checkmark"
        case .pending: return nil
        case .denied:  return "xmark"
        }
    }
}

struct StatusPill: View {
    let kind: StatusKind

    var body: some View {
        HStack(spacing: 5) {
            if let sym = kind.symbol {
                Image(systemName: sym)
                    .font(.system(size: 9, weight: .heavy))
            }
            Text(kind.label)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
                .textCase(.uppercase)
        }
        .foregroundStyle(kind.tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(kind.tint.opacity(0.10))
        .overlay(
            Capsule().strokeBorder(kind.tint.opacity(0.30), lineWidth: 1)
        )
        .clipShape(Capsule())
    }
}

/// Rounded "Active" pill with a leading dot — used for selected models / devices.
struct ActivePill: View {
    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.dsEmerald)
                .frame(width: 5, height: 5)
            Text("Active")
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(Color.dsEmerald)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color.dsEmerald.opacity(0.12))
        .overlay(Capsule().strokeBorder(Color.dsEmerald.opacity(0.3), lineWidth: 1))
        .clipShape(Capsule())
    }
}
