#if SEEDBOX_DIRECT
import Combine
import Sparkle
import SwiftUI

// Sparkle updates only the GitHub direct-download build. The App Store and
// Steam deliver their own updates, so this file compiles only into the
// "Seed Box Direct" target (SEEDBOX_DIRECT). The structure follows Sparkle's
// documented SwiftUI setup:
// https://sparkle-project.org/documentation/programmatic-setup/

/// Mirrors whether Sparkle can start a check right now, so the menu item is
/// disabled while a check is already underway.
@MainActor
final class CheckForUpdatesModel: ObservableObject {
    @Published private(set) var canCheckForUpdates = false

    init(updater: SPUUpdater) {
        updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }
}

/// The "Check for Updates…" command in the app menu.
struct CheckForUpdatesButton: View {
    @ObservedObject private var model: CheckForUpdatesModel
    private let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        model = CheckForUpdatesModel(updater: updater)
    }

    var body: some View {
        Button(AppStrings.Commands.checkForUpdates, action: updater.checkForUpdates)
            .disabled(!model.canCheckForUpdates)
    }
}
#endif
