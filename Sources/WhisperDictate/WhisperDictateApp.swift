import SwiftUI

@main
struct WhisperDictateApp: App {
    @StateObject private var controller = DictationController()
    @StateObject private var deviceCatalog = AudioDeviceCatalog()
    @StateObject private var shortcutBindings = ShortcutBindings()
    @State private var shortcuts: ShortcutManager?

    var body: some Scene {
        // Primary window: redesigned dashboard with sidebar + per-page detail.
        // Push-to-talk binding is configurable; defaults to ⌥.
        WindowGroup("WhisperDictate", id: "WhisperDictate") {
            DashboardWindow()
                .environmentObject(controller)
                .environmentObject(controller.history)
                .environmentObject(deviceCatalog)
                .environmentObject(shortcutBindings)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    if shortcuts == nil {
                        let mgr = ShortcutManager(controller: controller)
                        mgr.start()
                        shortcuts = mgr
                    }
                }
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Menu bar agent: status + manual start/stop. The window can be opened
        // from the menu, ⌘,, or the Dock icon.
        MenuBarExtra {
            MenuBarView(controller: controller)
        } label: {
            Image(systemName: controller.state.menuBarSymbol)
        }
        .menuBarExtraStyle(.menu)

        // ⌘, opens this scene; the in-window Settings panel is the canonical surface.
        Settings {
            SettingsView()
        }
    }
}
