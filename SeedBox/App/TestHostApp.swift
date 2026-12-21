#if DEBUG
import SwiftUI

/// The app that runs in place of ``SeedBoxApp`` while it hosts the unit tests.
///
/// The test host has the same bundle identifier as the user's own copy, so it
/// shares that copy's container and settings. Starting the real app there would
/// refresh the user's real library, which can archive, prune, enable, and
/// disable mods. This app has no window and never creates
/// ``ModManagerViewModel/shared``.
struct TestHostApp: App {
    /// XCTest sets its own environment variables before it starts the host.
    static let isHostingTests = ProcessInfo.processInfo.environment.keys
        .contains { $0.hasPrefix("XCTest") }

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
#endif
