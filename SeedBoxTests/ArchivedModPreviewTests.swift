import XCTest
@testable import SeedBox

/// Which files Restore History can open in Quick Look.
final class ArchivedModPreviewTests: SeedBoxTestCase {
    func testManifestAndSettingsArePreviewableWhenPresent() throws {
        let folderURL = try makeArchivedModFolder()
        try writeManifest(name: "Archived", to: folderURL)
        try Data("{}".utf8).write(to: folderURL.appendingPathComponent("config.json"))

        let archivedMod = try scannedMod()

        XCTAssertEqual(archivedMod.manifestFileURL?.lastPathComponent, "manifest.json")
        XCTAssertEqual(archivedMod.configFileURL?.lastPathComponent, "config.json")
        XCTAssertEqual(
            archivedMod.configFileURL?.deletingLastPathComponent().lastPathComponent,
            folderURL.lastPathComponent
        )
    }

    func testSettingsAreFoundBesideAManifestInASubfolder() throws {
        let modURL = try makeArchivedModFolder()
            .appendingPathComponent("Alpha", isDirectory: true)
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Archived", to: modURL)
        try Data("{}".utf8).write(to: modURL.appendingPathComponent("config.json"))

        let archivedMod = try scannedMod()

        let configFileURL = try XCTUnwrap(archivedMod.configFileURL)
        assertSameFileURL(configFileURL, modURL.appendingPathComponent("config.json"))
    }

    func testModWithoutSettingsOffersOnlyItsManifest() throws {
        let folderURL = try makeArchivedModFolder()
        try writeManifest(name: "Archived", to: folderURL)

        let archivedMod = try scannedMod()

        XCTAssertNotNil(archivedMod.manifestFileURL)
        XCTAssertNil(archivedMod.configFileURL)
    }

    func testSettingsThatAreALinkOrAFolderAreNeverPreviewable() throws {
        let folderURL = try makeArchivedModFolder()
        try writeManifest(name: "Archived", to: folderURL)
        let outsideURL = temporaryDirectory.appendingPathComponent("outside.json")
        try Data("{}".utf8).write(to: outsideURL)
        let configURL = folderURL.appendingPathComponent("config.json")

        try FileManager.default.createSymbolicLink(at: configURL, withDestinationURL: outsideURL)
        XCTAssertNil(try scannedMod().configFileURL)

        try FileManager.default.removeItem(at: configURL)
        try FileManager.default.createDirectory(at: configURL, withIntermediateDirectories: false)
        XCTAssertNil(try scannedMod().configFileURL)
    }

    func testAModWhoseManifestIsALinkIsNotListed() throws {
        let folderURL = try makeArchivedModFolder()
        let outsideFolder = temporaryDirectory.appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideFolder, withIntermediateDirectories: true)
        try writeManifest(name: "Outside", to: outsideFolder)
        try FileManager.default.createSymbolicLink(
            at: folderURL.appendingPathComponent("manifest.json"),
            withDestinationURL: outsideFolder.appendingPathComponent("manifest.json")
        )

        XCTAssertTrue(try ModArchive.archivedMods(in: archiveDirectory).isEmpty)
    }

    private var archiveDirectory: URL {
        temporaryDirectory.appendingPathComponent("Archived Mods", isDirectory: true)
    }

    private func makeArchivedModFolder() throws -> URL {
        let folderURL = archiveDirectory
            .appendingPathComponent("2026-01-02T03-04-05Z-deleted", isDirectory: true)
            .appendingPathComponent("ArchivedMod", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL
    }

    private func scannedMod() throws -> ArchivedModInfo {
        try XCTUnwrap(ModArchive.archivedMods(in: archiveDirectory).first)
    }
}
