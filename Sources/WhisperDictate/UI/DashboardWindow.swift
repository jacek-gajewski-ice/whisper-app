import SwiftUI

struct DashboardWindow: View {
    @StateObject private var router = Router()
    @EnvironmentObject var controller: DictationController
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var deviceCatalog: AudioDeviceCatalog

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            VStack(spacing: 0) {
                Topbar()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        detail
                            .frame(maxWidth: 880, alignment: .leading)
                            .padding(.horizontal, 28)
                            .padding(.top, 24)
                            .padding(.bottom, 32)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Color.dsBg)
        }
        .background(Color.dsBg)
        .preferredColorScheme(.dark)
        .environmentObject(router)
        .environmentObject(controller)
        .environmentObject(history)
        .environmentObject(deviceCatalog)
    }

    @ViewBuilder
    private var detail: some View {
        switch router.current {
        case .dashboard:    DashboardPanel()
        case .transcribe:   TranscribePanel()
        case .history:      HistoryPanel()
        case .models:       ModelsPanel()
        case .enhancement:  EnhancementPanel()
        case .aiProviders:  AIProvidersPanel()
        case .permissions:  PermissionsPanel()
        case .audio:        AudioInputPanel()
        case .dictionary:   DictionaryPanel()
        case .settings:     SettingsPanel()
        }
    }
}
