#if DEBUG
import SwiftUI

/// The app that runs in place of ``SeedBoxApp`` while it hosts the unit tests.
///
/// The test host has the same bundle identifier as the user's own copy, so it
/// shares that copy's container and settings. Starting the real app there would
/// refresh the user's real library, which can archive, prune, enable, and
/// disable mods. This app has no window, and ``ModManagerViewModel/shared``
/// starts from nothing in case the system asks the host for Shortcuts entities.
struct TestHostApp: App {
    /// XCTest sets its own environment variables before it starts the host.
    static let isHostingTests = ProcessInfo.processInfo.environment.keys
        .contains { $0.hasPrefix("XCTest") }

    /// A view model with no saved Mods folder, whose files go to a temporary
    /// directory.
    @MainActor
    static func makeEmptyViewModel() -> ModManagerViewModel {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TestHost-\(UUID().uuidString)", isDirectory: true)
        guard let defaults = UserDefaults(suiteName: directory.lastPathComponent) else {
            preconditionFailure("A new UUID can't name an existing defaults domain.")
        }
        return ModManagerViewModel(
            defaults: defaults,
            modSetDirectory: directory.appendingPathComponent(
                StardewInstall.modSetFolderName,
                isDirectory: true
            ),
            folderChangeNotifier: UserNotificationModFolderChangeNotifier.shared,
            sourceFileTrash: SystemSourceFileTrash(),
            updateChecker: SMAPIModUpdateClient()
        )
    }

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
#endif
