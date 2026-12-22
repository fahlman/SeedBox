import AppKit
#if SEEDBOX_DIRECT
import Sparkle
#endif
import SwiftUI

// The `Debug Tests` configuration starts `TestHostApp` instead.
#if !SEEDBOX_TEST_HOST
@main
#endif
struct SeedBoxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var menuBarCompanion = MenuBarCompanionState(defaults: .standard)
    @State private var settingsNavigation = SettingsNavigation()
    #if SEEDBOX_DIRECT
    // One updater for the app's lifetime; it schedules Sparkle's update checks.
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    #endif

    var body: some Scene {
        Window(AppStrings.App.name, id: "mod-manager") {
            ModManagerWindow(settingsNavigation: settingsNavigation)
                .frame(minWidth: 780, minHeight: 560)
        }
        .windowStyle(.titleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1100, height: 720)
        .defaultLaunchBehavior(.presented)
        .commandsRemoved()
        .commands {
            SeedBoxCommands()
            #if SEEDBOX_DIRECT
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updaterController.updater)
            }
            #endif
        }

        Window(AppStrings.Help.windowTitle, id: "help") {
            HelpView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        MenuBarExtra(
            AppStrings.App.name,
            systemImage: "puzzlepiece.extension.fill",
            isInserted: $menuBarCompanion.isEnabled
        ) {
            MenuBarContentView(viewModel: .shared)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsSceneView(
                menuBarCompanion: menuBarCompanion,
                settingsNavigation: settingsNavigation
            )
                #if SEEDBOX_DIRECT
                .environment(\.appUpdater, updaterController.updater)
                #endif
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        CrashDiagnosticsCollector.shared.start()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
