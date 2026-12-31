import Darwin
import XCTest
@testable import SeedBox

/// A new copy of a mod gets the player's files from the old one.
final class ModPlayerFilesTests: SeedBoxTestCase {
    func testAnUpdateKeepsWhatTheGameSavedInTheFolder() throws {
        let mod = try makeInstalledVersion("1.0.0", shipping: ["assets/old.json"])
        try write("my farm", to: "data/Farm_123.json", in: mod.url)

        let result = try update(mod, to: "2.0.0", shipping: ["assets/new.json"])

        XCTAssertFalse(result.settingsPreservationFailed)
        XCTAssertEqual(
            try files(in: mod.url),
            ["assets/new.json", "data/Farm_123.json", "manifest.json"],
            "A file that only the old version came with is left out."
        )
        XCTAssertEqual(try text(of: "data/Farm_123.json", in: mod.url), "my farm")
        XCTAssertEqual(
            try files(in: result.archivedURL),
            ["assets/old.json", "data/Farm_123.json", "manifest.json"]
        )
    }

    /// The files an update carries over arrive together with the new version.
    func testTheNextUpdateKeepsThemToo() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("favorites", to: "favorites.json", in: mod.url)
        try update(mod, to: "2.0.0", shipping: ["assets/new.json"])
        try setArrival(in: mod.url)

        try update(mod, to: "3.0.0")

        XCTAssertEqual(try files(in: mod.url), ["favorites.json", "manifest.json"])
        XCTAssertEqual(try text(of: "favorites.json", in: mod.url), "favorites")
    }

    /// Starting the game right after adding a mod is enough for this.
    func testAFileSavedRightAfterSeedBoxAddedTheModIsKept() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try update(mod, to: "2.0.0", shipping: ["assets/old.json"])
        try write("my farm", to: "Farm_123.json", in: mod.url)

        try update(mod, to: "3.0.0")

        XCTAssertEqual(try files(in: mod.url), ["Farm_123.json", "manifest.json"])
        XCTAssertEqual(try text(of: "Farm_123.json", in: mod.url), "my farm")
    }

    /// Copying gives the files new dates, all later than what Seed Box noted.
    func testAModThatWasCopiedSinceLeavesItsOldFilesBehind() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try update(mod, to: "2.0.0", shipping: ["assets/old.json"])
        try setArrival(in: mod.url, daysAgo: -1)

        try update(mod, to: "3.0.0")

        XCTAssertEqual(try files(in: mod.url), ["manifest.json"])
    }

    func testAModThatTookMinutesToCopyLeavesItsOldFilesBehind() throws {
        let pictures = ["a.png", "x.png", "y.png", "z.png"]
        let mod = try makeInstalledVersion("1.0.0", shipping: pictures)
        try setArrival(
            of: ["a.png", "manifest.json", "x.png", "y.png", "z.png"],
            in: mod.url,
            secondsBetweenFiles: 50
        )
        try write("favorites", to: "favorites.json", in: mod.url)

        try update(mod, to: "2.0.0")

        XCTAssertEqual(try files(in: mod.url), ["favorites.json", "manifest.json"])
    }

    func testALockedFileIsStillKnownAsAddedAtTheNextUpdate() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("favorites", to: "favorites.json", in: mod.url)
        let favoritesPath = mod.url.appendingPathComponent("favorites.json").path
        XCTAssertEqual(lchflags(favoritesPath, UInt32(UF_IMMUTABLE)), 0)
        defer {
            try? FileManager.default.unlockItem(at: temporaryDirectory)
        }

        try update(mod, to: "2.0.0")
        try update(mod, to: "3.0.0")

        XCTAssertEqual(try files(in: mod.url), ["favorites.json", "manifest.json"])
    }

    /// Files in a folder that is moved keep the dates they had in it.
    func testAFolderThatWasMovedInCountsAsAdded() throws {
        let mod = try makeInstalledVersion("1.0.0", shipping: ["assets/old.json"])
        let backupURL = temporaryDirectory.appendingPathComponent("Backup", isDirectory: true)
        try write("my farm", to: "data/farms/Farm_123.json", in: backupURL)
        try setArrival(in: backupURL, daysAgo: 30)
        try FileManager.default.moveItem(
            at: backupURL.appendingPathComponent("data"),
            to: mod.url.appendingPathComponent("data")
        )

        try update(mod, to: "2.0.0")

        XCTAssertEqual(try files(in: mod.url), ["data/farms/Farm_123.json", "manifest.json"])
    }

    /// Unzipping a version over the one before it leaves files with older dates.
    func testAVersionThatWasUnzippedOverAnOlderOneStaysBehind() throws {
        let mod = try makeInstalledVersion("1.0.0", shipping: ["assets/older.json"])
        try write("shipped", to: "assets/old.json", in: mod.url)
        try setArrival(in: mod.url, daysAgo: 30)
        try setArrival(of: ["assets/old.json", "manifest.json"], in: mod.url)
        try write("favorites", to: "favorites.json", in: mod.url)

        try update(mod, to: "2.0.0")

        XCTAssertEqual(try files(in: mod.url), ["favorites.json", "manifest.json"])
    }

    func testSettingsSavedRightAfterInstallingDoNotHideTheFilesAfterThem() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("my settings", to: "config.json", in: mod.url)
        try write("my farm", to: "Farm_123.json", in: mod.url)
        try setArrival(
            of: ["manifest.json", "config.json", "Farm_123.json"],
            in: mod.url,
            secondsBetweenFiles: 50
        )

        try update(mod, to: "2.0.0")

        XCTAssertEqual(try files(in: mod.url), ["Farm_123.json", "config.json", "manifest.json"])
    }

    func testTheNewVersionsFileWins() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("added", to: "i18n/fr.json", in: mod.url)

        let result = try update(mod, to: "2.0.0", shipping: ["i18n/fr.json"])

        XCTAssertFalse(result.settingsPreservationFailed)
        XCTAssertEqual(try text(of: "i18n/fr.json", in: mod.url), "shipped with 2.0.0")
    }

    func testAModThatIsOffKeepsThemWithoutHiddenFilesOrLinks() throws {
        let mod = try makeInstalledVersion("1.0.0", enabled: false)
        try write("favorites", to: "favorites.json", in: mod.url)
        try write("Finder", to: ".DS_Store", in: mod.url)
        try write("cache", to: ".cache/a.json", in: mod.url)
        let outsideURL = temporaryDirectory.appendingPathComponent("outside.json")
        try Data().write(to: outsideURL)
        try FileManager.default.createSymbolicLink(
            at: mod.url.appendingPathComponent("link.json"),
            withDestinationURL: outsideURL
        )

        try update(mod, to: "2.0.0")

        XCTAssertEqual(try files(in: mod.url), ["favorites.json", "manifest.json"])
    }

    func testAFileThatCannotBeCopiedIsReported() throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("one", to: "data/one.json", in: mod.url)
        try write("two", to: "two.json", in: mod.url)

        // The new version has a file where the old one has a folder.
        let result = try update(mod, to: "2.0.0", shipping: ["data"])

        XCTAssertTrue(result.settingsPreservationFailed)
        XCTAssertEqual(try files(in: mod.url), ["data", "manifest.json", "two.json"])
        XCTAssertEqual(try text(of: "data/one.json", in: result.archivedURL), "one")
    }

    @MainActor
    func testKeepingTheNewestCopyKeepsTheSettingsOfTheOneInUse() async throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("my settings", to: "config.json", in: mod.url)
        try write("favorites", to: "favorites.json", in: mod.url)
        let newURL = try makeInstalledMod(
            name: "Alpha",
            in: mod.install,
            folderName: "Alpha 2",
            version: "2.0.0"
        )
        let viewModel = await makeReadyViewModel(for: mod.install, defaults: try makeIsolatedUserDefaults())

        let duplicates = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        await viewModel.resolveDuplicateGroup(id: duplicates.id)

        XCTAssertEqual(viewModel.state.mods.map(\.versionText), ["2.0.0"])
        XCTAssertEqual(try files(in: newURL), ["config.json", "favorites.json", "manifest.json"])
        XCTAssertEqual(try text(of: "config.json", in: newURL), "my settings")
        XCTAssertEqual(viewModel.state.archivedMods.map(\.versionText), ["1.0.0"])
    }

    @MainActor
    func testKeepingTheNewestCopyReplacesNothingInIt() async throws {
        let mod = try makeInstalledVersion("1.0.0", enabled: false)
        for path in ["config.json", "favorites.json", "notes.json"] {
            try write("old", to: path, in: mod.url)
        }
        let newURL = try makeInstalledMod(
            name: "Alpha",
            in: mod.install,
            folderName: "Alpha 2",
            version: "2.0.0"
        )
        for path in ["config.json", "notes.json"] {
            try write("new", to: path, in: newURL)
        }
        let viewModel = await makeReadyViewModel(for: mod.install, defaults: try makeIsolatedUserDefaults())

        let duplicates = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        await viewModel.resolveDuplicateGroup(id: duplicates.id)

        XCTAssertEqual(
            try ["config.json", "favorites.json", "notes.json"].map { try text(of: $0, in: newURL) },
            ["new", "old", "new"]
        )
        XCTAssertTrue(
            viewModel.state.activityMessage.contains(AppStrings.Status.playerFilesLeftBehind("Alpha")),
            "The old settings stayed behind, so Seed Box says where they are."
        )
        XCTAssertEqual(viewModel.state.pendingActionNotice?.title, viewModel.state.activityMessage)
    }

    /// Saving the selected Mod Set afterwards must not make it look like a success.
    @MainActor
    func testKeepingTheNewestCopyReportsWhatItCouldNotCopy() async throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("one", to: "data/one.json", in: mod.url)
        let newURL = try makeInstalledMod(
            name: "Alpha",
            in: mod.install,
            folderName: "Alpha 2",
            version: "2.0.0"
        )
        // The new version has a file where the old one has a folder.
        try write("shipped with 2.0.0", to: "data", in: newURL)
        let viewModel = await makeReadyViewModel(for: mod.install, defaults: try makeIsolatedUserDefaults())
        await viewModel.createModSet(named: "Favorites")
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSetName, "Favorites")

        let duplicates = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        await viewModel.resolveDuplicateGroup(id: duplicates.id)

        XCTAssertEqual(viewModel.state.mods.map(\.versionText), ["2.0.0"])
        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
        XCTAssertTrue(
            viewModel.state.activityMessage.contains(AppStrings.Status.playerFilesLeftBehind("Alpha"))
        )
        XCTAssertEqual(viewModel.state.pendingActionNotice?.title, viewModel.state.activityMessage)
    }

    @MainActor
    func testKeepingTheNewestCopyReportsEverythingThatFailed() async throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("one", to: "data/one.json", in: mod.url)
        let newURL = try makeInstalledMod(
            name: "Alpha",
            in: mod.install,
            folderName: "Alpha 2",
            version: "2.0.0"
        )
        try write("shipped with 2.0.0", to: "data", in: newURL)
        let viewModel = await makeReadyViewModel(for: mod.install, defaults: try makeIsolatedUserDefaults())
        await viewModel.createModSet(named: "Favorites")
        let duplicates = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: mod.install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o500)
        defer {
            try? setPermissions(0o755)
        }

        await viewModel.resolveDuplicateGroup(id: duplicates.id)

        let shownMessage = try XCTUnwrap(viewModel.state.pendingActionNotice?.title)
        for message in [
            AppStrings.Status.playerFilesLeftBehind("Alpha"),
            AppStrings.Status.couldNotSaveModSet("")
        ] {
            XCTAssertTrue(shownMessage.contains(message), shownMessage)
        }
    }

    @MainActor
    func testAddingModsReportsEverythingThatFailed() async throws {
        let mod = try makeInstalledVersion("1.0.0")
        try write("one", to: "data/one.json", in: mod.url)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
        let updateURL = try makeModPackage(name: "Alpha", in: downloadsURL, version: "2.0.0")
        // The new version has a file where the old one has a folder.
        try write("shipped with 2.0.0", to: "data", in: updateURL)
        let addedURL = try makeModPackage(name: "Bravo", in: downloadsURL, version: "3.0.0")
        let defaults = try makeIsolatedUserDefaults()
        // Without an offer about the downloads, the message is shown by itself.
        ModManagerPreferences(defaults: defaults).suppressAddModsSuccessNotification = true
        let viewModel = await makeReadyViewModel(for: mod.install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: mod.install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o500)
        defer {
            try? setPermissions(0o755)
        }

        await viewModel.addMods(from: [updateURL, addedURL])

        XCTAssertEqual(viewModel.state.mods.map(\.versionText).sorted(), ["2.0.0", "3.0.0"])
        let shownMessage = try XCTUnwrap(viewModel.state.pendingActionNotice?.title)
        for message in [
            AppStrings.Status.playerFilesLeftBehind("Alpha"),
            AppStrings.Status.couldNotSaveModSet("")
        ] {
            XCTAssertTrue(shownMessage.contains(message), shownMessage)
        }
    }

    // MARK: - Helpers

    private struct InstalledVersion {
        var install: StardewInstall
        var url: URL
    }

    /// A mod that has been in the Mods folder for a day.
    private func makeInstalledVersion(
        _ version: String,
        enabled: Bool = true,
        shipping paths: [String] = []
    ) throws -> InstalledVersion {
        let install = try makeInstall()
        let url = try makeInstalledMod(name: "Alpha", in: install, enabled: enabled, version: version)
        for path in paths {
            try write("shipped with \(version)", to: path, in: url)
        }
        try setArrival(in: url)
        return InstalledVersion(install: install, url: url)
    }

    @discardableResult
    private func update(
        _ mod: InstalledVersion,
        to version: String,
        shipping paths: [String] = []
    ) throws -> UpdatedModResult {
        let downloadURL = try makeModPackage(
            name: "Alpha",
            in: temporaryDirectory.appendingPathComponent("Download \(version)", isDirectory: true),
            version: version
        )
        for path in paths {
            try write("shipped with \(version)", to: path, in: downloadURL)
        }
        return try XCTUnwrap(ModLibrary.installMods(from: [downloadURL], into: mod.install).updated.first)
    }

    private func write(_ text: String, to path: String, in folderURL: URL) throws {
        let url = folderURL.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
    }

    private func text(of path: String, in folderURL: URL) throws -> String {
        try String(contentsOf: folderURL.appendingPathComponent(path), encoding: .utf8)
    }

    private func files(in folderURL: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folderURL.path)
            .filter { path in
                try folderURL.appendingPathComponent(path)
                    .resourceValues(forKeys: [.isDirectoryKey])
                    .isDirectory != true
            }
            .sorted()
    }

    /// Makes files and folders look as if they appeared a while ago, all of them
    /// unless `paths` names some.
    private func setArrival(
        of paths: [String]? = nil,
        in folderURL: URL,
        daysAgo: Int = 1,
        secondsBetweenFiles: Int = 0
    ) throws {
        var attributes = attrlist()
        attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        var date = timespec(
            tv_sec: Int(Date.now.timeIntervalSince1970) - daysAgo * 86_400,
            tv_nsec: 0
        )
        for path in try paths ?? FileManager.default.subpathsOfDirectory(atPath: folderURL.path) {
            XCTAssertEqual(
                setattrlist(
                    folderURL.appendingPathComponent(path).path,
                    &attributes,
                    &date,
                    MemoryLayout<timespec>.size,
                    0
                ),
                0
            )
            date.tv_sec += secondsBetweenFiles
        }
    }
}
