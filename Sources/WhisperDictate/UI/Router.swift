import SwiftUI

enum Route: String, CaseIterable, Identifiable {
    case dashboard, transcribe, history, models, enhancement, aiProviders
    case permissions, audio, dictionary, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard:   return "Dashboard"
        case .transcribe:  return "Transcribe"
        case .history:     return "History"
        case .models:      return "AI Models"
        case .enhancement: return "Enhancement"
        case .aiProviders: return "AI Providers"
        case .permissions: return "Permissions"
        case .audio:       return "Audio Input"
        case .dictionary:  return "Dictionary"
        case .settings:    return "Settings"
        }
    }

    var sidebarLabel: String { title }

    var symbol: String {
        switch self {
        case .dashboard:   return "square.grid.2x2"
        case .transcribe:  return "mic"
        case .history:     return "clock"
        case .models:      return "cpu"
        case .enhancement: return "sparkles"
        case .aiProviders: return "bolt.horizontal.circle"
        case .permissions: return "shield"
        case .audio:       return "headphones"
        case .dictionary:  return "book.closed"
        case .settings:    return "gearshape"
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var current: Route = .dashboard
}
