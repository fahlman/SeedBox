import XCTest
@testable import SeedBox

#if !SEEDBOX_TEST_HOST
#error("Run the tests in the Debug Tests configuration. Any other one starts the real app, which opens the user's library.")
#endif

class SeedBoxTestCase: XCTestCase {
    var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
    }

    func makeInstall() throws -> StardewInstall {
        try makeInstall(modsDirectory: makeModsDirectory())
    }

    /// An install whose archives, sets, journals, and unpacked imports all stay
    /// in this test's temporary directory.
    func makeInstall(modsDirectory: URL) -> StardewInstall {
        let modSetDirectory = temporaryDirectory
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Seed Box", isDirectory: true)
            .appendingPathComponent("Mod Sets", isDirectory: true)

        return StardewInstall(
            modsDirectory: modsDirectory,
            modSetDirectory: modSetDirectory,
            temporaryDirectory: temporaryDirectory
        )
    }

    /// The folders an app using `install` would have. Its searches for the game
    /// find only what the test puts in its temporary directory.
    func makeFolders(for install: StardewInstall) -> AppFolders {
        AppFolders(
            homeDirectory: temporaryDirectory.appendingPathComponent("Home", isDirectory: true),
            applicationsDirectory: temporaryDirectory
                .appendingPathComponent("Applications", isDirectory: true),
            modSetDirectory: install.modSetDirectoryURL,
            temporaryDirectory: install.temporaryDirectory
        )
    }

    /// Makes a folder that holds one abandoned staging folder, old enough to be
    /// cleaned up.
    func makeTemporaryRoot(
        named name: String,
        abandonedPrefix: String,
        markerFileName: String,
        age: TimeInterval
    ) throws -> (root: URL, abandoned: URL) {
        let root = temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let abandoned = try SecureTemporaryWorkspace.create(
            in: root,
            prefix: abandonedPrefix,
            markerFileName: markerFileName
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-age)],
            ofItemAtPath: abandoned.path
        )
        return (root, abandoned)
    }

    func makeModsDirectory() throws -> URL {
        let modsDirectory = temporaryDirectory
            .appendingPathComponent("Stardew Valley")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")
            .appendingPathComponent("Mods")
        try FileManager.default.createDirectory(
            at: modsDirectory,
            withIntermediateDirectories: true
        )
        return modsDirectory
    }

    @MainActor
    func makeIsolatedUserDefaults() throws -> UserDefaults {
        let suiteName = "SeedBoxTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    @MainActor
    func waitUntil(
        timeout: Duration = .seconds(2),
        condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() {
                return
            }

            try await Task.sleep(nanoseconds: 20_000_000)
        }

        XCTFail("Timed out waiting for condition.", file: file, line: line)
    }

    func assertSameFileURL(
        _ actualURL: URL,
        _ expectedURL: URL,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(
            actualURL.standardizedFileURL.resolvingSymlinksInPath().path,
            expectedURL.standardizedFileURL.resolvingSymlinksInPath().path,
            file: file,
            line: line
        )
    }

    func assertIsInside(
        _ url: URL,
        _ directory: URL,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let components = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let parent = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        XCTAssertTrue(
            components.count > parent.count && components.starts(with: parent),
            "\(url.path) is outside \(directory.path).",
            file: file,
            line: line
        )
    }

    /// Reads the stored Mod Sets the way the app does, and expects no problems.
    func loadModSets(
        in install: StardewInstall,
        mods: [ModInfo],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> [ModSet] {
        let result = try ModSetStore.loadSets(install: install, currentMods: mods)
        XCTAssertEqual(result.issues, [], file: file, line: line)
        return result.sets
    }

    /// The state of a loaded library in `install` with nothing wrong. Each test
    /// changes only what it is about.
    func makeState(
        install: StardewInstall,
        mods: [ModInfo] = [],
        modSets: [ModSet] = [defaultModSet],
        userSmartModSets: [UserSmartModSet] = []
    ) -> ModManagerState {
        ModManagerState(
            modsDirectoryPath: install.modDirectoryURL.path,
            status: install.status(),
            hasSavedFolderAccess: true,
            mods: mods,
            invalidModFolders: [],
            archivedMods: [],
            archiveSummary: ModArchiveSummary(),
            archiveSettings: ArchiveSettings(
                automaticallyPrunesExpiredArchives: false,
                retentionDays: ArchiveSettings.defaultRetentionDays
            ),
            hasLoadedMods: true,
            modSets: modSets,
            userSmartModSets: userSmartModSets,
            selectedModSetID: ModSetStore.defaultSetID,
            appliedModSetID: ModSetStore.defaultSetID,
            activityStatus: nil,
            auditTrail: AuditTrailState(
                logPath: install.auditLogURL.path,
                entries: [],
                lastErrorMessage: nil
            ),
            pendingSourceCleanupOffer: nil
        )
    }

    static let defaultModSet = ModSet(
        id: ModSetStore.defaultSetID,
        name: ModSetStore.defaultSetName,
        disabledFolderNames: [],
        isEditable: false
    )

    /// A mod that isn't on disk, for tests that only look at its description.
    func makeMod(
        name: String,
        folderName: String? = nil,
        version: String = "1.0.0",
        uniqueID: String? = nil,
        enabled: Bool = true
    ) -> ModInfo {
        let enabledFolderName = folderName ?? name.replacingOccurrences(of: " ", with: "")
        let diskFolderName = enabled ? enabledFolderName : ".\(enabledFolderName)"
        return ModInfo(
            folderName: diskFolderName,
            url: temporaryDirectory.appendingPathComponent(diskFolderName, isDirectory: true),
            isEnabled: enabled,
            manifest: ModManifest(
                name: name,
                author: "Test Author",
                version: version,
                uniqueID: uniqueID ?? "Test.\(enabledFolderName)"
            )
        )
    }

    func modEnabledStates(in mods: [ModInfo]) -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: mods.map { ($0.displayName, $0.isEnabled) })
    }

    @discardableResult
    func makeInstalledMod(
        name: String,
        in install: StardewInstall,
        folderName: String? = nil,
        enabled: Bool = true,
        author: String = "Test Author",
        version: String = "1.2.3",
        description: String = "A test mod.",
        uniqueID: String? = nil,
        contentPackForUniqueID: String? = nil,
        contentPackForMinimumVersion: String? = nil,
        updateKeys: [String] = [],
        dependencies: [(uniqueID: String, isRequired: Bool?)] = [],
        dependencyMinimumVersions: [String: String] = [:]
    ) throws -> URL {
        try makeModPackage(
            name: name,
            in: install.modDirectoryURL,
            folderName: folderName,
            enabled: enabled,
            author: author,
            version: version,
            description: description,
            uniqueID: uniqueID,
            contentPackForUniqueID: contentPackForUniqueID,
            contentPackForMinimumVersion: contentPackForMinimumVersion,
            updateKeys: updateKeys,
            dependencies: dependencies,
            dependencyMinimumVersions: dependencyMinimumVersions
        )
    }

    @discardableResult
    func makeModPackage(
        name: String,
        in parentDirectoryURL: URL,
        folderName: String? = nil,
        enabled: Bool = true,
        author: String = "Test Author",
        version: String = "1.2.3",
        description: String = "A test mod.",
        uniqueID: String? = nil,
        contentPackForUniqueID: String? = nil,
        contentPackForMinimumVersion: String? = nil,
        updateKeys: [String] = [],
        dependencies: [(uniqueID: String, isRequired: Bool?)] = [],
        dependencyMinimumVersions: [String: String] = [:]
    ) throws -> URL {
        let folderName = folderName ?? name.replacingOccurrences(of: " ", with: "")
        let normalizedFolderName = folderName.trimmingPrefix(Character("."))
        let diskFolderName = enabled ? normalizedFolderName : ".\(normalizedFolderName)"
        let modURL = parentDirectoryURL.appendingPathComponent(diskFolderName)

        try writeManifest(
            name: name,
            to: modURL,
            author: author,
            version: version,
            description: description,
            uniqueID: uniqueID,
            contentPackForUniqueID: contentPackForUniqueID,
            contentPackForMinimumVersion: contentPackForMinimumVersion,
            updateKeys: updateKeys,
            dependencies: dependencies,
            dependencyMinimumVersions: dependencyMinimumVersions
        )
        return modURL
    }

    /// Adds mods the way the app does: it previews the selection, then installs
    /// what the preview offers.
    @discardableResult
    func addMods(
        from sourceURLs: [URL],
        into install: StardewInstall
    ) throws -> ModInstallResult {
        let preview = try ModLibrary.previewImport(from: sourceURLs, into: install)
        defer {
            ModLibrary.discardImportPreview(preview)
        }
        return try ModLibrary.installPreview(preview, into: install)
    }

    /// Adds mods through the view model's preview, as the app's Add button does.
    @MainActor
    func addMods(
        from sourceURLs: [URL],
        to viewModel: ModManagerViewModel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        switch await viewModel.prepareImportPreview(from: sourceURLs) {
        case .success(let session):
            await viewModel.addPreviewedMods(session)
        case .failure(let outcome):
            XCTFail("Expected an import preview, got \(outcome).", file: file, line: line)
        }
    }

    func makeDownloadsDirectory() throws -> URL {
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
        return downloadsURL
    }

    /// A view model that touches nothing outside this test: no notifications,
    /// no network, and its own Trash folder.
    @MainActor
    func makeViewModel(
        for install: StardewInstall,
        defaults: UserDefaults,
        selectedModSetID: String = ModSetStore.defaultSetID,
        modsFolderMonitor: ModsFolderMonitoring = ModsFolderMonitor(),
        folderChangeNotifier: ModFolderChangeNotifying = SpyModFolderChangeNotifier(),
        updateChecker: ModUpdateChecking = UnexpectedModUpdateChecker(),
        searchIndex: any SeedBoxSearchIndexing = SpySearchIndex()
    ) -> ModManagerViewModel {
        ModManagerViewModel(
            defaults: defaults,
            folders: makeFolders(for: install),
            selectedModSetID: selectedModSetID,
            modsFolderMonitor: modsFolderMonitor,
            folderChangeNotifier: folderChangeNotifier,
            sourceFileTrash: makeSourceFileTrash(),
            updateChecker: updateChecker,
            searchIndex: searchIndex
        )
    }

    var trashDirectory: URL {
        temporaryDirectory.appendingPathComponent("Trash", isDirectory: true)
    }

    func makeSourceFileTrash() -> SourceFileTrashing {
        TemporarySourceFileTrash(directory: trashDirectory)
    }

    @MainActor
    func makeReadyViewModel(
        for install: StardewInstall,
        defaults: UserDefaults
    ) async -> ModManagerViewModel {
        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        return viewModel
    }

    /// Opens a `.seedboxset` file and agrees to import it, as the window does.
    @MainActor
    func reviewAndImportModSet(
        from url: URL,
        with viewModel: ModManagerViewModel
    ) async throws {
        await viewModel.reviewModSetImport(fromFileAt: url)
        let pending = try XCTUnwrap(viewModel.state.pendingModSetImports.last)
        await viewModel.finishModSetImport(pending, adding: true)
    }

    /// Writes a mod's manifest, making the mod's folder first if it isn't there.
    func writeManifest(
        name: String,
        to directoryURL: URL,
        author: String = "Test Author",
        version: String = "1.2.3",
        description: String = "A test mod.",
        uniqueID: String? = nil,
        contentPackForUniqueID: String? = nil,
        contentPackForMinimumVersion: String? = nil,
        updateKeys: [String] = [],
        dependencies: [(uniqueID: String, isRequired: Bool?)] = [],
        dependencyMinimumVersions: [String: String] = [:]
    ) throws {
        var manifest: [String: Any] = [
            "Name": name,
            "Author": author,
            "Version": version,
            "Description": description,
            "UniqueID": uniqueID ?? "Test.\(name.replacingOccurrences(of: " ", with: ""))"
        ]

        if !updateKeys.isEmpty {
            manifest["UpdateKeys"] = updateKeys
        }

        if let contentPackForUniqueID {
            var contentPackFor: [String: Any] = [
                "UniqueID": contentPackForUniqueID
            ]
            if let contentPackForMinimumVersion {
                contentPackFor["MinimumVersion"] = contentPackForMinimumVersion
            }

            manifest["ContentPackFor"] = contentPackFor
        }

        if !dependencies.isEmpty {
            manifest["Dependencies"] = dependencies.map { dependency in
                var encodedDependency: [String: Any] = [
                    "UniqueID": dependency.uniqueID
                ]

                if let isRequired = dependency.isRequired {
                    encodedDependency["IsRequired"] = isRequired
                }
                if let minimumVersion = dependencyMinimumVersions[dependency.uniqueID] {
                    encodedDependency["MinimumVersion"] = minimumVersion
                }

                return encodedDependency
            }
        }

        let data = try JSONSerialization.data(
            withJSONObject: manifest,
            options: [.prettyPrinted, .sortedKeys]
        )
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(to: directoryURL.appendingPathComponent("manifest.json"))
    }
}

/// Counts the notifications a view model asks for instead of posting them.
final class SpyModFolderChangeNotifier: ModFolderChangeNotifying {
    private(set) var notificationCount = 0

    func notifyModsFolderChanged() {
        notificationCount += 1
    }
}

/// Reports changes only when a test asks it to.
final class SpyModsFolderMonitor: ModsFolderMonitoring {
    var onChange: (@MainActor () -> Void)?
    private(set) var watchedPath: String?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func startWatching(_ url: URL, securityScopedAccess: SecurityScopedAccessToken) throws {
        watchedPath = url.standardizedFileURL.resolvingSymlinksInPath().path
        startCount += 1
        securityScopedAccess.stop()
    }

    func stopWatching() {
        watchedPath = nil
        stopCount += 1
    }

    @MainActor
    func simulateChange() {
        onChange?()
    }
}

/// Stands in for the user's Trash. Each item gets its own folder, so items with
/// the same name don't collide.
private struct TemporarySourceFileTrash: SourceFileTrashing {
    let directory: URL

    func moveToTrash(_ url: URL) throws -> URL? {
        let itemDirectory = directory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let trashedURL = itemDirectory.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.createDirectory(
            at: itemDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.moveItem(at: url, to: trashedURL)
        return trashedURL
    }
}

/// Stands in for Spotlight and remembers each version of the index.
@MainActor
final class SpySearchIndex: SeedBoxSearchIndexing {
    private(set) var versions: [[SeedBoxEntity]] = []
    var failsToDelete = false

    func deleteSeedBoxItems() async throws {
        if failsToDelete {
            throw CocoaError(.featureUnsupported)
        }
        versions.append([])
    }

    func index(_ entities: [SeedBoxEntity]) async throws {
        versions[versions.count - 1] = entities
    }

    /// What Spotlight shows under the name of each mod in the index now.
    var modSubtitles: [String] {
        versions.last?.filter { $0.kind == .mod }.compactMap(\.subtitle) ?? []
    }
}

/// Fails a test that checks for updates without saying what the answer is.
struct UnexpectedModUpdateChecker: ModUpdateChecking {
    func checkForUpdates(
        _ queries: [ModUpdateQuery],
        apiVersion: String?
    ) async throws -> [ModUpdateCheckResult] {
        XCTFail("This test did not expect a check for mod updates.")
        throw URLError(.notConnectedToInternet)
    }
}
