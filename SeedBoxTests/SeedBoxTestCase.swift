import XCTest
@testable import SeedBox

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

    /// An install whose archives, sets, and journals all stay in this test's
    /// temporary directory.
    func makeInstall(modsDirectory: URL) -> StardewInstall {
        let modSetDirectory = temporaryDirectory
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Seed Box", isDirectory: true)
            .appendingPathComponent("Mod Sets", isDirectory: true)

        return StardewInstall(
            modsDirectory: modsDirectory,
            modSetDirectory: modSetDirectory
        )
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

    func modEnabledStates(in mods: [ModInfo]) -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: mods.map { ($0.displayName, $0.isEnabled) })
    }

    @discardableResult
    func makeInstalledMod(
        name: String,
        in install: StardewInstall,
        folderName: String? = nil,
        enabled: Bool = true,
        version: String = "1.2.3",
        uniqueID: String? = nil,
        contentPackForUniqueID: String? = nil,
        updateKeys: [String] = [],
        dependencies: [(uniqueID: String, isRequired: Bool?)] = []
    ) throws -> URL {
        try makeModPackage(
            name: name,
            in: install.modDirectoryURL,
            folderName: folderName,
            enabled: enabled,
            version: version,
            uniqueID: uniqueID,
            contentPackForUniqueID: contentPackForUniqueID,
            updateKeys: updateKeys,
            dependencies: dependencies
        )
    }

    @discardableResult
    func makeModPackage(
        name: String,
        in parentDirectoryURL: URL,
        folderName: String? = nil,
        enabled: Bool = true,
        version: String = "1.2.3",
        uniqueID: String? = nil,
        contentPackForUniqueID: String? = nil,
        updateKeys: [String] = [],
        dependencies: [(uniqueID: String, isRequired: Bool?)] = []
    ) throws -> URL {
        let folderName = folderName ?? name.replacingOccurrences(of: " ", with: "")
        let normalizedFolderName = folderName.trimmingPrefix(Character("."))
        let diskFolderName = enabled ? normalizedFolderName : ".\(normalizedFolderName)"
        let modURL = parentDirectoryURL.appendingPathComponent(diskFolderName)

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: name,
            to: modURL,
            version: version,
            uniqueID: uniqueID,
            contentPackForUniqueID: contentPackForUniqueID,
            updateKeys: updateKeys,
            dependencies: dependencies
        )
        return modURL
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
        updateChecker: ModUpdateChecking = UnexpectedModUpdateChecker()
    ) -> ModManagerViewModel {
        ModManagerViewModel(
            defaults: defaults,
            modSetDirectory: install.modSetDirectoryURL,
            selectedModSetID: selectedModSetID,
            modsFolderMonitor: modsFolderMonitor,
            folderChangeNotifier: folderChangeNotifier,
            sourceFileTrash: makeSourceFileTrash(),
            updateChecker: updateChecker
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

/// Stands in for the user's Trash.
private struct TemporarySourceFileTrash: SourceFileTrashing {
    let directory: URL

    func moveToTrash(_ url: URL) throws -> URL? {
        let trashedURL = directory.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try FileManager.default.moveItem(at: url, to: trashedURL)
        return trashedURL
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
