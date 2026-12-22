import Darwin
import Foundation
import XCTest
@testable import SeedBox

/// Mods with files that someone locked in Finder or that are read-only.
final class LockedModTests: SeedBoxTestCase {
    override func tearDownWithError() throws {
        // What is still locked couldn't be deleted.
        try? FileManager.default.unlockItem(at: temporaryDirectory)
        try super.tearDownWithError()
    }

    func testAddingALockedModInstallsACopyThatIsNotLocked() throws {
        let install = try makeInstall()
        let downloadURL = try makeModPackage(name: "Apples", in: makeDownloadsDirectory())
        try lock(downloadURL.appendingPathComponent("manifest.json"))
        try lock(downloadURL)

        let result = try addMods(from: [downloadURL], into: install)

        let installedURL = try XCTUnwrap(result.installed.first).destinationURL
        XCTAssertFalse(FileManager.default.isLocked(at: installedURL))
        XCTAssertTrue(FileManager.default.isLocked(at: downloadURL))
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), ["Apples"])
    }

    func testAddingAReadOnlyModInstallsACopyThatCanBeChanged() throws {
        let install = try makeInstall()
        let downloadURL = try makeModPackage(name: "Apples", in: makeDownloadsDirectory())
        try setPermissions(0o444, of: downloadURL.appendingPathComponent("manifest.json"))
        try setPermissions(0o555, of: downloadURL)

        let result = try addMods(from: [downloadURL], into: install)

        let installedURL = try XCTUnwrap(result.installed.first).destinationURL
        XCTAssertNoThrow(
            try Data().write(to: installedURL.appendingPathComponent("config.json"), options: .atomic)
        )
        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), ["Apples"])
    }

    func testALeftoverThatCannotBeDeletedDoesNotHideTheMods() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Apples", in: install)
        let leftoverURL = try makeLeftover(in: install)
        let fileManager = NothingDeletedFileManager()

        let result = try ModLibrary.scanWithDiagnostics(install: install, fileManager: fileManager)

        XCTAssertEqual(result.mods.map(\.displayName), ["Apples"])
        XCTAssertEqual(result.invalidFolders.map(\.folderName), [leftoverURL.lastPathComponent])
        XCTAssertEqual(result.invalidFolders.map(\.reason), [AppStrings.Problems.leftoverFolder])

        // Adding the mod that is in it installs it instead of updating the leftover.
        let downloadURL = try makeModPackage(name: "Pears", in: makeDownloadsDirectory())
        let locations = ModInstalledCatalog.locations(
            in: install.modDirectoryURL,
            fileManager: fileManager
        )
        XCTAssertEqual(locations.map(\.folderName), ["Apples"])
        XCTAssertEqual(try addMods(from: [downloadURL], into: install).installed.count, 1)
    }

    func testALockedLeftoverIsDeleted() throws {
        let install = try makeInstall()
        let leftoverURL = try makeLeftover(in: install)
        try lock(leftoverURL.appendingPathComponent("0-Pears/manifest.json"))
        try lock(leftoverURL.appendingPathComponent("0-Pears"))

        let result = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertTrue(result.mods.isEmpty)
        XCTAssertTrue(result.invalidFolders.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftoverURL.path))
    }

    func testAnExpiredCopyWithALockStaysAndTheOthersAreRemoved() throws {
        let install = try makeInstall()
        let archivedURLs = try ["Apples", "Pears", "Plums"].map { name in
            try ModArchive.archive(
                makeInstalledMod(name: name, in: install),
                into: install,
                reason: .updated,
                date: Date(timeIntervalSinceNow: -100 * 86_400)
            )
        }
        try lock(archivedURLs[1].appendingPathComponent("manifest.json"))
        try setPermissions(0o555, of: archivedURLs[2])

        let prunedCount = try ModArchive.pruneExpiredArchives(in: install)

        XCTAssertEqual(prunedCount, 2)
        XCTAssertEqual(
            archivedURLs.map { ModManifestReader.directoryContainsManifest($0) },
            [false, true, false]
        )
    }

    func testAnExpiredCopyThatCannotBeDeletedDoesNotKeepTheOthers() throws {
        let install = try makeInstall()
        let archivedURLs = try ["Apples", "Pears"].map { name in
            try ModArchive.archive(
                makeInstalledMod(name: name, in: install),
                into: install,
                reason: .updated,
                date: Date(timeIntervalSinceNow: -100 * 86_400)
            )
        }

        XCTAssertThrowsError(
            try ModArchive.pruneExpiredArchives(
                in: install,
                fileManager: FirstDeletionFailsFileManager()
            )
        )

        XCTAssertEqual(archivedURLs.filter { ModManifestReader.directoryContainsManifest($0) }.count, 1)
    }

    func testClearingExpiredCopiesKeepsAFolderSomeonePutThere() throws {
        let install = try makeInstall()
        let longAgo = Date(timeIntervalSince1970: 0)
        let expiredURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted,
            date: longAgo
        )
        let ownFolderURL = install.archivedModsDirectoryURL.appendingPathComponent("My Old Mods")
        try FileManager.default.createDirectory(at: ownFolderURL, withIntermediateDirectories: false)
        try FileManager.default.setAttributes(
            [.creationDate: longAgo, .modificationDate: longAgo],
            ofItemAtPath: ownFolderURL.path
        )

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)

        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFolderURL.path))
    }

    func testClearingAnExpiredCopyKeepsWhatSomeonePutBesideIt() throws {
        let install = try makeInstall()
        let expiredURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let ownFileURL = expiredURL.deletingLastPathComponent().appendingPathComponent("My Notes.txt")
        let ownFolderURL = expiredURL.deletingLastPathComponent().appendingPathComponent("My Mods")
        try Data().write(to: ownFileURL)
        try makeModPackage(name: "Plums", in: ownFolderURL)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredURL.path))
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)

        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFolderURL.path))
    }

    func testAnExpiredFolderWithoutAManifestIsCleared() throws {
        let install = try makeInstall()
        let folderURL = try makeInstalledMod(name: "Apples", in: install)
        try FileManager.default.removeItem(at: folderURL.appendingPathComponent("manifest.json"))
        let expiredURL = try ModArchive.archive(
            folderURL,
            into: install,
            reason: .updated,
            date: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)

        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredURL.deletingLastPathComponent().path))
    }

    func testAnExpiredCopyWithoutARecordLosesOnlyItsMods() throws {
        let install = try makeInstall()
        let expiredURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let containerURL = expiredURL.deletingLastPathComponent()
        try FileManager.default.removeItem(
            at: containerURL.appendingPathComponent(ModArchive.containerInfoFileName)
        )
        let ownFolderURL = containerURL.appendingPathComponent("My Pictures")
        try FileManager.default.createDirectory(at: ownFolderURL, withIntermediateDirectories: false)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)

        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFolderURL.path))
    }

    func testRestoringAnArchivedModKeepsOtherFilesBesideIt() throws {
        let install = try makeInstall()
        let archivedURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted
        )
        let otherFileURL = archivedURL.deletingLastPathComponent().appendingPathComponent("My Notes.txt")
        try Data().write(to: otherFileURL)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        XCTAssertEqual(try ModLibrary.restoreArchivedMods(archivedMods, into: install).count, 1)

        XCTAssertEqual(try ModLibrary.scan(install: install).map(\.folderName), ["Apples"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: otherFileURL.path))
    }

    func testDeletingAnArchivedModKeepsOtherFilesBesideIt() throws {
        let install = try makeInstall()
        let archivedURLs = try ["Apples", "Pears"].map { name in
            try ModArchive.archive(makeInstalledMod(name: name, in: install), into: install, reason: .deleted)
        }
        let containerURLs = archivedURLs.map { $0.deletingLastPathComponent() }
        let otherFileURL = containerURLs[0].appendingPathComponent("My Notes.txt")
        try Data().write(to: otherFileURL)
        try Data().write(to: containerURLs[1].appendingPathComponent(".DS_Store"))
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods, in: install), 2)

        XCTAssertTrue(FileManager.default.fileExists(atPath: otherFileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: containerURLs[1].path))
    }

    func testDeletingALockedArchivedModRemovesAllOfIt() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Apples", in: install)
        try Data().write(to: modURL.appendingPathComponent("config.json"))
        let archivedURL = try ModArchive.archive(modURL, into: install, reason: .deleted)
        try lock(archivedURL.appendingPathComponent("config.json"))
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)

        XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods, in: install), 1)

        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    func testAModWithALockedFileMovesToAnotherDiskCompletely() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Apples", in: install)
        let lockedURL = modURL.appendingPathComponent("assets/Apples.png")
        try FileManager.default.createDirectory(
            at: lockedURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: lockedURL)
        try lock(lockedURL)
        let destinationURL = temporaryDirectory.appendingPathComponent("Apples", isDirectory: true)

        try FileManager.default.moveItemToAnotherDisk(at: modURL, to: destinationURL)

        XCTAssertFalse(FileManager.default.fileExists(atPath: modURL.path))
        XCTAssertEqual(
            try FileManager.default.subpathsOfDirectory(atPath: destinationURL.path).sorted(),
            ["assets", "assets/Apples.png", "manifest.json"]
        )
        XCTAssertTrue(FileManager.default.isLocked(at: destinationURL))
    }

    func testAMoveToAnotherDiskThatStopsHalfwayPutsTheModBack() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Apples", in: install)
        try Data("settings".utf8).write(to: modURL.appendingPathComponent("config.json"))
        let destinationURL = temporaryDirectory.appendingPathComponent("Apples", isDirectory: true)
        let fileManager = InterruptedDeletionFileManager(folderURL: modURL)

        XCTAssertThrowsError(
            try fileManager.moveItemToAnotherDisk(at: modURL, to: destinationURL)
        )

        XCTAssertEqual(try folderNames(in: modURL), ["config.json", "manifest.json"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
    }

    func testAMoveToAnotherDiskLeavesWhatIsAlreadyThere() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Apples", in: install)
        let destinationURL = temporaryDirectory.appendingPathComponent("Apples", isDirectory: true)
        try makeModPackage(name: "Pears", in: temporaryDirectory, folderName: "Apples")

        XCTAssertThrowsError(
            try FileManager.default.moveItemToAnotherDisk(at: modURL, to: destinationURL)
        )

        XCTAssertTrue(ModManifestReader.directoryContainsManifest(modURL))
        XCTAssertTrue(ModManifestReader.directoryContainsManifest(destinationURL))
    }

    @MainActor
    func testALockedModThatWasAddedInFinderDoesNotHoldUpTheOthers() async throws {
        let install = try makeInstall()
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        for name in ["Apples", "Pears", "Plums"] {
            try makeInstalledMod(name: name, in: install)
        }
        try lock(install.modDirectoryURL.appendingPathComponent("Apples"))

        await viewModel.refreshAfterActivation()

        XCTAssertEqual(try folderNames(in: install.modDirectoryURL), [".Pears", ".Plums", "Apples"])
        XCTAssertEqual(viewModel.state.auditTrail.recentEntries.last?.action, .modsAdded)
        XCTAssertEqual(viewModel.state.auditTrail.recentEntries.last?.details["installed_state"], "mixed")
        XCTAssertEqual(viewModel.state.statusLineSeverity, .error)
        XCTAssertTrue(viewModel.state.statusLineMessage.contains("Apples"), viewModel.state.statusLineMessage)
    }

    func testUnlockingLeavesWhatALinkPointsAtLocked() throws {
        let folderURL = temporaryDirectory.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let otherURL = temporaryDirectory.appendingPathComponent("Other.txt")
        try Data().write(to: otherURL)
        try lock(otherURL)
        try FileManager.default.createSymbolicLink(
            at: folderURL.appendingPathComponent("Link"),
            withDestinationURL: otherURL
        )

        try FileManager.default.unlockItem(at: folderURL)

        XCTAssertTrue(FileManager.default.isLocked(at: otherURL))
    }

    /// A folder that Seed Box copied a mod into before it stopped.
    private func makeLeftover(in install: StardewInstall) throws -> URL {
        let leftoverURL = install.modDirectoryURL.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)\(UUID().uuidString)",
            isDirectory: true
        )
        try makeModPackage(name: "Pears", in: leftoverURL, folderName: "0-Pears")
        try Data().write(to: leftoverURL.appendingPathComponent(".seedbox-staging"))
        return leftoverURL
    }

    private func lock(_ url: URL) throws {
        XCTAssertEqual(lchflags(url.path, UInt32(UF_IMMUTABLE)), 0)
    }

    private func setPermissions(_ permissions: Int, of url: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: url.path
        )
    }

    private func folderNames(in directoryURL: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directoryURL.path).sorted()
    }
}

/// Stands for a disk that goes away while it deletes one folder.
private final class InterruptedDeletionFileManager: FileManager, @unchecked Sendable {
    private let folderURL: URL

    init(folderURL: URL) {
        self.folderURL = folderURL
        super.init()
    }

    override func removeItem(at url: URL) throws {
        guard url == folderURL else {
            try super.removeItem(at: url)
            return
        }
        try super.removeItem(at: folderURL.appendingPathComponent("manifest.json"))
        throw CocoaError(.fileWriteUnknown)
    }
}

/// Stands for a disk that refuses to delete one folder.
private final class FirstDeletionFailsFileManager: FileManager, @unchecked Sendable {
    private var hasFailed = false

    override func removeItem(at url: URL) throws {
        guard hasFailed else {
            hasFailed = true
            throw CocoaError(.fileWriteNoPermission)
        }
        try super.removeItem(at: url)
    }
}

/// Stands for a disk that refuses to delete anything.
private final class NothingDeletedFileManager: FileManager, @unchecked Sendable {
    override func removeItem(at url: URL) throws {
        throw CocoaError(.fileWriteNoPermission)
    }
}
