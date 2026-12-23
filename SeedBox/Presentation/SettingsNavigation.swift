import Observation

/// A section of the Settings window that a route can lead to.
enum SettingsSection: Hashable, Sendable {
    case diagnostics
}

/// Carries a requested section from the main window to the Settings window,
/// which is its own scene and may not be open yet.
@MainActor
@Observable
final class SettingsNavigation {
    var requestedSection: SettingsSection?
}
