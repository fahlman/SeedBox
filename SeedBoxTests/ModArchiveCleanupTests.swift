import XCTest
@testable import SeedBox

/// What the clean-up of old copies in Restore History deletes, and what it
/// leaves because someone else put it there.
final class ModArchiveCleanupTests: SeedBoxTestCase {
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

    func testACopyKeptForAnotherPeriodStillLosesOnlyItsOwnFolders() throws {
        let install = try makeInstall()
        let archivedURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let containerURL = archivedURL.deletingLastPathComponent()
        let ownFolderURL = containerURL.appendingPathComponent("My Mods")
        try makeModPackage(name: "Plums", in: ownFolderURL)

        try ModArchive.restartRetention(ofContainerAt: containerURL)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURL.path))

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install, olderThan: .distantFuture), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFolderURL.path))
    }

    /// The summary decides whether the command to clear old copies is available.
    func testWhatIsLeftBesideAClearedCopyDoesNotCountAsExpired() throws {
        let install = try makeInstall()
        let expiredURL = try ModArchive.archive(
            makeInstalledMod(name: "Apples", in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let recentDate = Date(timeIntervalSinceReferenceDate: 820_000_000)
        _ = try ModArchive.archive(
            makeInstalledMod(name: "Pears", in: install),
            into: install,
            reason: .deleted,
            date: recentDate
        )
        try Data().write(to: expiredURL.deletingLastPathComponent().appendingPathComponent("My Notes.txt"))

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install, olderThan: recentDate), 1)

        let summary = try ModArchive.summary(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(summary.archivedModCount, 1)
        XCTAssertEqual(summary.oldestArchiveDate, recentDate)
    }
}
