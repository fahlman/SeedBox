import XCTest
@testable import SeedBox

/// Mods that share a folder inside Mods, such as `Mods/Fruit/Apples` and
/// `Mods/Fruit/Pears`. The game loads each one as its own mod.
final class GroupedModTests: SeedBoxTestCase {
    func testUpdatingAGroupedModKeepsItsSettingsAndTheModsBesideIt() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let settings = Data(#"{"color": "red"}"#.utf8)
        try settings.write(to: group.apples.appendingPathComponent("config.json"))
        let downloadURL = try makeModPackage(
            name: "Apples",
            in: makeDownloadsDirectory(),
            version: "2.0.0"
        )

        let result = try ModLibrary.installMods(from: [downloadURL], into: install)

        XCTAssertTrue(result.installed.isEmpty)
        XCTAssertTrue(result.skipped.isEmpty)
        let update = try XCTUnwrap(result.updated.first)
        assertSameFileURL(update.destinationURL, group.apples)
        XCTAssertEqual(update.previousVersion, "1.0.0")
        XCTAssertTrue(update.preservedConfig)
        XCTAssertEqual(version(at: group.apples), "2.0.0")
        XCTAssertEqual(
            try Data(contentsOf: group.apples.appendingPathComponent("config.json")),
            settings
        )
        XCTAssertEqual(version(at: group.pears), "1.0.0")
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), ["Fruit"])
        XCTAssertEqual(version(at: update.archivedURL), "1.0.0")
    }

    func testAddingAGroupAgainUpdatesEachModInPlace() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install, enabled: false)
        let downloadURL = try makeDownloadsDirectory().appendingPathComponent("Fruit 2", isDirectory: true)
        try makeModPackage(name: "Apples", in: downloadURL, version: "2.0.0")
        try makeModPackage(name: "Pears", in: downloadURL, version: "2.0.0")

        let result = try ModLibrary.installMods(from: [downloadURL], into: install)

        XCTAssertTrue(result.installed.isEmpty)
        XCTAssertEqual(result.updated.count, 2)
        XCTAssertEqual(version(at: group.apples), "2.0.0")
        XCTAssertEqual(version(at: group.pears), "2.0.0")
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), [".Fruit"])
    }

    func testAddingAGroupedModFromTheModsFolderChangesNothing() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)

        let result = try ModLibrary.installMods(
            from: [group.pears],
            into: install,
            replacementPolicy: .replaceExisting
        )

        XCTAssertEqual(result.skipped.map(\.reason), [.alreadyInstalled])
        XCTAssertTrue(result.updated.isEmpty)
        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
    }

    func testAddingAModNamedLikeAGroupNeverReplacesTheGroup() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let downloadURL = try makeModPackage(name: "Fruit", in: makeDownloadsDirectory())

        let result = try ModLibrary.installMods(
            from: [downloadURL],
            into: install,
            replacementPolicy: .replaceExisting
        )

        XCTAssertEqual(result.installedURLs.map(\.lastPathComponent), ["Fruit 2"])
        XCTAssertTrue(result.skipped.isEmpty)
        XCTAssertTrue(result.updated.isEmpty)
        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
    }

    func testRestoringAnEarlierVersionPutsItBackInTheGroup() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let downloadURL = try makeModPackage(
            name: "Pears",
            in: makeDownloadsDirectory(),
            version: "2.0.0"
        )
        _ = try ModLibrary.installMods(from: [downloadURL], into: install)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.map(\.displayName), ["Pears"])

        let result = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        )

        assertSameFileURL(result.destinationURL, group.pears)
        XCTAssertEqual(version(at: group.pears), "1.0.0")
        XCTAssertEqual(version(at: group.apples), "1.0.0")
        XCTAssertEqual(result.archivedCurrentURL.flatMap(version(at:)), "2.0.0")
    }

    func testRestoringAGroupReplacesTheWholeGroup() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        try makeModPackage(name: "Pears", in: group.url, version: "2.0.0")
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.map(\.folderName), ["Fruit"])

        let result = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        )

        assertSameFileURL(result.destinationURL, group.url)
        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
        XCTAssertEqual(version(at: group.pears), "1.0.0")
        let replacedGroupURL = try XCTUnwrap(result.archivedCurrentURL)
        XCTAssertEqual(try folderNames(in: replacedGroupURL), ["Pears"])
    }

    func testRestoringAGroupLeavesCopiesOfItsModsElsewhereAlone() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        try makeModPackage(name: "Plums", in: group.url, version: "1.0.0")
        let copies = try ["Apples", "Pears"].map {
            try makeModPackage(name: $0, in: install.modDirectoryURL, version: "2.0.0")
        }
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        let result = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        )

        assertSameFileURL(result.destinationURL, group.url)
        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
        XCTAssertEqual(version(at: group.apples), "1.0.0")
        XCTAssertEqual(copies.map(version(at:)), ["2.0.0", "2.0.0"])
        let replacedGroupURL = try XCTUnwrap(result.archivedCurrentURL)
        XCTAssertEqual(try folderNames(in: replacedGroupURL), ["Plums"])
    }

    @MainActor
    func testKeepingTheNewestCopyLeavesTheModsBesideAnOlderOne() async throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        try makeModPackage(name: "Plums", in: group.url, enabled: false)
        let newerURL = try makeInstalledMod(name: "Apples", in: install, version: "2.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let duplicates = try XCTUnwrap(viewModel.state.duplicateGroups.first)

        await viewModel.resolveDuplicateGroup(id: duplicates.id)

        XCTAssertEqual(try folderNames(in: group.url), [".Plums", "Pears"])
        XCTAssertEqual(version(at: newerURL), "2.0.0")
        XCTAssertEqual(viewModel.state.archivedMods.map(\.folderName), ["Apples"])
        XCTAssertEqual(viewModel.state.archivedMods.map(\.versionText), ["1.0.0"])
    }

    func testAnExtraCopyIsToldApartFromAModAddedBesideItSinceTheLastRead() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let mods = try ModLibrary.scan(install: install)
        // This one comes first in the folder now.
        try makeModPackage(name: "Acorns", in: group.url)

        let archivedURLs = try ModLibrary.archiveCopies(mods, into: install)

        XCTAssertEqual(archivedURLs.map(\.lastPathComponent), ["Apples"])
        XCTAssertEqual(try folderNames(in: group.url), ["Acorns", "Pears"])
    }

    func testAnExtraCopyGoesWithTheFolderAroundItIfNothingElseIsInIt() throws {
        let install = try makeInstall()
        let folderURL = install.modDirectoryURL.appendingPathComponent("Download", isDirectory: true)
        try makeModPackage(name: "Apples", in: folderURL)
        let mods = try ModLibrary.scan(install: install)

        let archivedURLs = try ModLibrary.archiveCopies(mods, into: install)

        XCTAssertEqual(archivedURLs.map(\.lastPathComponent), ["Download"])
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), [])
    }

    func testRestoringAGroupNeverReplacesOneModElsewhere() throws {
        let install = try makeInstall()
        let group = try makeGroup(in: install)
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        let newerURLs = try ["Apples", "Pears"].map {
            try makeInstalledMod(name: $0, in: install, version: "2.0.0")
        }
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        let result = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        )

        assertSameFileURL(result.destinationURL, group.url)
        XCTAssertNil(result.archivedCurrentURL)
        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
        XCTAssertEqual(newerURLs.map(version(at:)), ["2.0.0", "2.0.0"])
    }

    func testRestoringAGroupNeverReplacesAModWithItsName() throws {
        let install = try makeInstall()
        _ = try makeGroup(in: install)
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        let modURL = try makeInstalledMod(name: "Fruit", in: install, version: "1.0.0")
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        XCTAssertThrowsError(try ModLibrary.restoreArchivedMods(archivedMods, into: install))

        XCTAssertEqual(version(at: modURL), "1.0.0")
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), ["Fruit"])
        XCTAssertEqual(
            try ModArchive.archivedMods(in: install.archivedModsDirectoryURL).map(\.folderName),
            ["Fruit"]
        )
    }

    func testRestoringAFolderAroundOneModNeverReplacesAGroup() throws {
        let install = try makeInstall()
        let folderURL = install.modDirectoryURL.appendingPathComponent("Download", isDirectory: true)
        try makeModPackage(name: "Apples", in: folderURL, version: "0.9.0")
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        let group = try makeGroup(in: install)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        let result = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        )

        assertSameFileURL(result.destinationURL, group.apples)
        XCTAssertEqual(result.archivedCurrentURL.flatMap(version(at:)), "1.0.0")
        XCTAssertEqual(version(at: group.pears), "1.0.0")
    }

    func testRestoringAFolderAroundOneModNeverReplacesAGroupWithItsName() throws {
        let install = try makeInstall()
        let folderURL = install.modDirectoryURL.appendingPathComponent("Fruit", isDirectory: true)
        try makeModPackage(name: "Plums", in: folderURL)
        let entry = try XCTUnwrap(ModLibrary.scan(install: install).first)
        _ = try ModLibrary.archive(entry, into: install)
        let group = try makeGroup(in: install)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        XCTAssertThrowsError(try ModLibrary.restoreArchivedMods(archivedMods, into: install))

        XCTAssertEqual(try folderNames(in: group.url), ["Apples", "Pears"])
        XCTAssertEqual(
            try ModArchive.archivedMods(in: install.archivedModsDirectoryURL).map(\.displayName),
            ["Plums"]
        )
    }

    private func makeGroup(
        in install: StardewInstall,
        enabled: Bool = true
    ) throws -> (url: URL, apples: URL, pears: URL) {
        let groupURL = install.modDirectoryURL
            .appendingPathComponent(enabled ? "Fruit" : ".Fruit", isDirectory: true)
        return (
            url: groupURL,
            apples: try makeModPackage(name: "Apples", in: groupURL, version: "1.0.0"),
            pears: try makeModPackage(name: "Pears", in: groupURL, version: "1.0.0")
        )
    }

    private func version(at modURL: URL) -> String? {
        ModManifestReader.loadManifest(
            at: modURL.appendingPathComponent(ModManifestReader.fileName)
        )?.version
    }

    private func folderNames(in directoryURL: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directoryURL.path).sorted()
    }
}
