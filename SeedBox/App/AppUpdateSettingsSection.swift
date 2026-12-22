#if SEEDBOX_DIRECT
import Combine
import Sparkle
import SwiftUI

extension EnvironmentValues {
    /// The app's only updater, set on the Settings scene.
    @Entry var appUpdater: SPUUpdater?
}

/// Follows Sparkle's automatic update choices. Sparkle stores them and asks for
/// them once, possibly while Settings is open, so nothing here keeps a copy.
@MainActor
final class AppUpdateSettingsModel: ObservableObject {
    @Published private(set) var checksAutomatically = false
    @Published private(set) var installsAutomatically = false
    @Published private(set) var canInstallAutomatically = false

    init(updater: SPUUpdater) {
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .assign(to: &$checksAutomatically)
        updater.publisher(for: \.automaticallyDownloadsUpdates)
            .assign(to: &$installsAutomatically)
        updater.publisher(for: \.allowsAutomaticUpdates)
            .assign(to: &$canInstallAutomatically)
    }
}

/// The Settings section for how the GitHub download updates itself. The App
/// Store and Steam deliver their own updates, so their builds don't have it.
struct AppUpdateSettingsSection: View {
    @Environment(\.appUpdater) private var updater

    var body: some View {
        if let updater {
            Section(AppStrings.Settings.appUpdatesSection) {
                AppUpdateToggles(updater: updater)
            }
        }
    }
}

private struct AppUpdateToggles: View {
    @StateObject private var model: AppUpdateSettingsModel
    private let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        _model = StateObject(wrappedValue: AppUpdateSettingsModel(updater: updater))
    }

    var body: some View {
        Toggle(
            AppStrings.Settings.checkForAppUpdatesToggle,
            isOn: Binding(
                get: { model.checksAutomatically },
                set: { updater.automaticallyChecksForUpdates = $0 }
            )
        )

        Toggle(
            AppStrings.Settings.installAppUpdatesToggle,
            isOn: Binding(
                get: { model.installsAutomatically },
                set: { updater.automaticallyDownloadsUpdates = $0 }
            )
        )
        .disabled(!model.canInstallAutomatically)
    }
}
#endif
