import SwiftUI

enum SidebarTab: String, CaseIterable, Identifiable {
    case dashboard, setup, settings, about
    var id: String { rawValue }

    var label: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .setup: return "Setup"
        case .settings: return "Settings"
        case .about: return "About"
        }
    }
    var systemImage: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.50percent"
        case .setup: return "wand.and.stars"
        case .settings: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

struct MainWindow: View {
    @State private var selection: SidebarTab? = .dashboard

    var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $selection) { tab in
                NavigationLink(value: tab) {
                    Label(tab.label, systemImage: tab.systemImage)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("WhisperDictate")
            .frame(minWidth: 180)
        } detail: {
            Group {
                switch selection ?? .dashboard {
                case .dashboard: DashboardView()
                case .setup:     SetupGuideView()
                case .settings:  SettingsView()
                case .about:     AboutView()
                }
            }
            .frame(minWidth: 520, minHeight: 480)
        }
    }
}
