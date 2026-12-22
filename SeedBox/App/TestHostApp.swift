#if SEEDBOX_TEST_HOST
import SwiftUI
import Synchronization

/// The app that hosts the unit tests, in place of ``SeedBoxApp``.
///
/// Starting the real app would refresh the user's library, which can archive,
/// prune, enable, and disable mods. Only the `Debug Tests` configuration
/// compiles this app, and it's the only app that configuration can start. The
/// configuration also has its own bundle identifier, so the host never shares
/// the installed app's container or settings.
@main
struct TestHostApp: App {
    /// Whether this app is what started, set only by starting it.
    private(set) static var hasStarted = false

    /// Holds everything ``ModManagerViewModel/shared`` uses in this app.
    static let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("TestHost-\(UUID().uuidString)", isDirectory: true)

    init() {
        Self.hasStarted = true
    }

    /// The view model for ``ModManagerViewModel/shared``, in case the system
    /// asks the host for Shortcuts entities. It has no saved Mods folder.
    static func makeSharedViewModel() -> ModManagerViewModel {
        guard let defaults = UserDefaults(suiteName: directory.lastPathComponent) else {
            preconditionFailure("A new UUID can't name an existing defaults domain.")
        }
        return makeViewModel(
            in: directory,
            defaults: defaults,
            modsFolderMonitor: ModsFolderMonitor(),
            services: RefusingServices()
        )
    }

    /// A view model whose folders are all inside `directory`, and that can't
    /// reach anything else.
    static func makeViewModel(
        in directory: URL,
        defaults: UserDefaults,
        modsFolderMonitor: ModsFolderMonitoring,
        services: RefusingServices
    ) -> ModManagerViewModel {
        ModManagerViewModel(
            defaults: defaults,
            folders: AppFolders(
                homeDirectory: directory.appendingPathComponent("Home", isDirectory: true),
                applicationsDirectory: directory
                    .appendingPathComponent("Applications", isDirectory: true),
                modSetDirectory: directory
                    .appendingPathComponent(
                        StardewInstall.applicationSupportFolderName,
                        isDirectory: true
                    )
                    .appendingPathComponent(StardewInstall.modSetFolderName, isDirectory: true),
                temporaryDirectory: directory
            ),
            modsFolderMonitor: modsFolderMonitor,
            folderChangeNotifier: services,
            sourceFileTrash: services,
            updateChecker: services,
            searchIndex: RefusingSearchIndex()
        )
    }

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

/// Refuses to change what Spotlight finds.
@MainActor
final class RefusingSearchIndex: SeedBoxSearchIndexing {
    func deleteSeedBoxItems() async throws {
        throw CocoaError(.featureUnsupported)
    }

    func index(_ entities: [SeedBoxEntity]) async throws {
        throw CocoaError(.featureUnsupported)
    }
}

/// Refuses to notify the user, use the Trash, or use the network, and records
/// each request.
final class RefusingServices: ModFolderChangeNotifying, SourceFileTrashing, ModUpdateChecking {
    enum Request: Equatable {
        case notifyModsFolderChanged
        case moveToTrash(URL)
        case checkForUpdates
    }

    private let requests = Mutex<[Request]>([])

    var refusedRequests: [Request] {
        requests.withLock { $0 }
    }

    func notifyModsFolderChanged() {
        refuse(.notifyModsFolderChanged)
    }

    func moveToTrash(_ url: URL) throws -> URL? {
        refuse(.moveToTrash(url))
        throw CocoaError(.featureUnsupported)
    }

    func checkForUpdates(
        _ queries: [ModUpdateQuery],
        apiVersion: String?
    ) async throws -> [ModUpdateCheckResult] {
        refuse(.checkForUpdates)
        throw CocoaError(.featureUnsupported)
    }

    private func refuse(_ request: Request) {
        requests.withLock { $0.append(request) }
    }
}
#endif
