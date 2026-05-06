import SwiftUI
import AppKit

/// Closes the dashboard SwiftUI auto-opens on launch so the app behaves as a
/// pure menu-bar agent. Combined with `LSUIElement=YES` in Info.plist this
/// keeps the Dock and ⌘-Tab clean. The user reopens the dashboard on demand
/// from the menu-bar dropdown.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            for window in NSApp.windows where window.canBecomeMain {
                window.close()
            }
        }
    }
}

@main
struct WhisperDictateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = DictationController()
    @StateObject private var deviceCatalog = AudioDeviceCatalog()
    @StateObject private var shortcutBindings = ShortcutBindings()
    @StateObject private var promptStore = PromptStore()
    @StateObject private var enhancementService = EnhancementService()
    @StateObject private var router = Router()

    @State private var enhancementWired = false

    var body: some Scene {
        // Primary window: redesigned dashboard with sidebar + per-page detail.
        // Hidden on launch by AppDelegate; user reopens via the menu-bar dropdown.
        WindowGroup("WhisperDictate", id: "WhisperDictate") {
            DashboardWindow()
                .environmentObject(controller)
                .environmentObject(controller.history)
                .environmentObject(deviceCatalog)
                .environmentObject(shortcutBindings)
                .environmentObject(promptStore)
                .environmentObject(enhancementService)
                .environmentObject(router)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    if !enhancementWired {
                        controller.enhancementService = enhancementService
                        controller.promptStore = promptStore
                        enhancementWired = true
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
                .environmentObject(shortcutBindings)
                .onAppear {
                    if !enhancementWired {
                        controller.enhancementService = enhancementService
                        controller.promptStore = promptStore
                        enhancementWired = true
                    }
                }
        } label: {
            Image(systemName: controller.state.menuBarSymbol)
        }
        .menuBarExtraStyle(.menu)

        // ⌘, opens this scene; the in-window Settings panel is the canonical surface.
        Settings {
            SettingsView()
                .environmentObject(shortcutBindings)
        }
    }
}
