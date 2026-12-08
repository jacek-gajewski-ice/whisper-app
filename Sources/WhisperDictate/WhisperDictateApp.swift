import SwiftUI
import AppKit

/// Closes the dashboard SwiftUI auto-opens on launch so the app behaves as a
/// pure menu-bar agent. Combined with `LSUIElement=YES` in Info.plist this
/// keeps the Dock and ⌘-Tab clean. The user reopens the dashboard on demand
/// from the menu-bar dropdown. While setup is incomplete the dashboard stays
/// open in front, so a new user sees the "Finish setup" checklist first.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            let keepOpen = !SetupStatus.current().isComplete
            for window in NSApp.windows where window.canBecomeMain {
                if keepOpen { window.makeKeyAndOrderFront(nil) } else { window.close() }
            }
            if keepOpen { NSApp.activate(ignoringOtherApps: true) }
        }
    }
}

@main
struct WhisperDictateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = DictationController()
    @StateObject private var deviceCatalog = AudioDeviceCatalog()
    @StateObject private var shortcutBindings = ShortcutBindings()
    @StateObject private var router = Router()
    @StateObject private var modelDownloader = ModelDownloader()
    @StateObject private var fileTranscription = FileTranscription()

    // Runs before any StateObject is built, so FileTranscription and the pickers read the stored code.
    init() {
        Defaults.storeLanguageAtLaunchIfUnset()
    }

    var body: some Scene {
        // Primary window: redesigned dashboard with sidebar + per-page detail.
        // Hidden on launch by AppDelegate; user reopens via the menu-bar dropdown.
        WindowGroup("WhisperDictate", id: "WhisperDictate") {
            DashboardWindow()
                .environmentObject(controller)
                .environmentObject(controller.history)
                .environmentObject(deviceCatalog)
                .environmentObject(shortcutBindings)
                .environmentObject(controller.promptStore)
                .environmentObject(controller.enhancementService)
                .environmentObject(router)
                .environmentObject(modelDownloader)
                .environmentObject(fileTranscription)
                .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                SettingsButton(router: router)
            }
        }

        // Menu bar agent: status + manual start/stop. The dashboard window is
        // reopened from this menu (there is no Dock icon); "Settings…" opens it on the Settings page.
        MenuBarExtra {
            MenuBarView(controller: controller, router: router)
                .environmentObject(shortcutBindings)
        } label: {
            Image(systemName: controller.state.menuBarSymbol)
                .accessibilityLabel("WhisperDictate, \(controller.state.description)")
        }
        .menuBarExtraStyle(.menu)
    }
}
