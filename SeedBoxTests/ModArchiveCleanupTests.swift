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

    /// Without the record, nothing tells a copy from a mod that someone put there.
    func testAnExpiredCopyWithoutARecordStays() throws {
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

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)

        XCTAssertTrue(FileManager.default.fileExists(atPath: expiredURL.path))
        XCTAssertNil(try ModArchive.summary(in: install.archivedModsDirectoryURL).oldestArchiveDate)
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

    /// The notes keep the container and its record. A name in the record says nothing
    /// about a folder that came there later.
    func testAFolderInThePlaceOfACopyStays() throws {
        enum Removal: CaseIterable {
            case inFinder, restore, deletion
        }
        for removal in Removal.allCases {
            let install = makeInstall(
                modsDirectory: temporaryDirectory.appendingPathComponent("\(removal)/Mods", isDirectory: true)
            )
            let archivedURL = try archiveLongAgo("Apples", in: install)
            let containerURL = archivedURL.deletingLastPathComponent()
            let notesURL = containerURL.appendingPathComponent("My Notes.txt")
            try Data().write(to: notesURL)
            let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
                .filter { $0.containerURL.lastPathComponent == containerURL.lastPathComponent }
            XCTAssertEqual(archivedMods.count, 1)
            switch removal {
            case .inFinder:
                try FileManager.default.removeItem(at: archivedURL)
            case .restore:
                XCTAssertEqual(try ModLibrary.restoreArchivedMods(archivedMods, into: install).count, 1)
            case .deletion:
                XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods, in: install), 1)
            }
            let ownFileURL = archivedURL.appendingPathComponent("Mine.txt")
            try FileManager.default.createDirectory(at: archivedURL, withIntermediateDirectories: false)
            try Data().write(to: ownFileURL)

            for _ in 1...2 {
                XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0, "\(removal)")
            }

            XCTAssertTrue(FileManager.default.fileExists(atPath: ownFileURL.path), "\(removal)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: notesURL.path), "\(removal)")
        }
    }

    /// It is the same folder as before, but the person put it there this time.
    func testARestoredModThatSomeonePutsBackStays() throws {
        let install = try makeInstall()
        let archivedURL = try archiveLongAgo("Apples", in: install)
        try Data().write(to: archivedURL.deletingLastPathComponent().appendingPathComponent("My Notes.txt"))
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        let restoredURL = try XCTUnwrap(
            ModLibrary.restoreArchivedMods(archivedMods, into: install).first
        ).destinationURL
        try FileManager.default.moveItem(at: restoredURL, to: archivedURL)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)

        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    func testOnlyTheCopiesThatAreStillThereAreCleared() throws {
        let install = try makeInstall()
        let modURLs = try ["Apples", "Pears"].map { try makeInstalledMod(name: $0, in: install) }
        let archivedURLs = try ModArchive.archive(
            modURLs,
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        try FileManager.default.removeItem(at: archivedURLs[0])
        try FileManager.default.createDirectory(at: archivedURLs[0], withIntermediateDirectories: false)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)

        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURLs[0].path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURLs[1].path))
    }

    /// The person moves the first copy aside and puts their own folder there while the
    /// second mod still moves.
    func testAFolderThatReplacesACopyDuringTheMoveStays() throws {
        let install = try makeInstall()
        let plan = try ModArchive.prepareArchiveMoves(
            for: try ["Apples", "Pears"].map { try makeInstalledMod(name: $0, in: install) },
            in: install.archivedModsDirectoryURL,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let replacedURL = plan.destinationURLs[0]
        let otherCopyURL = plan.destinationURLs[1]
        let asideURL = temporaryDirectory.appendingPathComponent("Moved Aside")
        let ownFileURL = replacedURL.appendingPathComponent("Mine.txt")

        try ModArchive.perform(plan, context: install.fileMoveTransactionContext()) { sourceURL, destinationURL in
            if destinationURL.lastPathComponent == otherCopyURL.lastPathComponent {
                try FileManager.default.moveItem(at: replacedURL, to: asideURL)
                try FileManager.default.createDirectory(at: replacedURL, withIntermediateDirectories: false)
                try Data().write(to: ownFileURL)
            }
            try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        }

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)

        XCTAssertTrue(FileManager.default.fileExists(atPath: ownFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: asideURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherCopyURL.path))
    }

    /// The person puts the first mod back into the archive while the second one is
    /// still being restored.
    func testAModPutBackDuringARestoreStays() throws {
        let install = try makeInstall()
        let archivedURLs = try ModArchive.archive(
            ["Apples", "Pears"].map { try makeInstalledMod(name: $0, in: install) },
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.map(\.folderName), ["Apples", "Pears"])

        _ = try ModLibrary.restoreArchivedMods(archivedMods, into: install) { sourceURL, destinationURL in
            try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
            if sourceURL.lastPathComponent == "Pears" {
                try FileManager.default.moveItem(
                    at: install.modDirectoryURL.appendingPathComponent("Apples"),
                    to: archivedURLs[0]
                )
            }
        }

        for _ in 1...2 {
            XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURLs[0].path))
    }

    /// A move to another disk copies the folder and deletes the first one, so the copy
    /// is another folder.
    func testACopyMovedToAnotherDiskIsClearedOnceItIsRecorded() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Apples", in: install)
        let plan = try ModArchive.prepareArchiveMoves(
            for: [modURL],
            in: install.archivedModsDirectoryURL,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let archivedURL = try XCTUnwrap(plan.destinationURLs.first)
        try FileManager.default.copyItem(at: modURL, to: archivedURL)
        try FileManager.default.removeItem(at: modURL)

        // Seed Box was stopped right after the move.
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertNil(try ModArchive.summary(in: install.archivedModsDirectoryURL).oldestArchiveDate)

        ModArchive.recordCopies([try XCTUnwrap(SourceFileIdentity(url: archivedURL))], of: plan)
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plan.containerURL.path))
    }

    /// Neither is what Seed Box or Finder keeps under that name.
    func testTakingTheLastCopyKeepsOtherItemsWithTheNamesOfItsOwnFiles() throws {
        for (index, restores) in [true, false].enumerated() {
            let install = makeInstall(
                modsDirectory: temporaryDirectory.appendingPathComponent("Game \(index)/Mods", isDirectory: true)
            )
            let archiveURL = install.archivedModsDirectoryURL
            var keptURLs: [URL] = []
            // A container of Seed Box, and two folders that someone made.
            let containerURL = try archiveLongAgo("Apples \(index)", in: install).deletingLastPathComponent()
            keptURLs.append(containerURL.appendingPathComponent(".DS_Store/Mine.txt"))
            let ownFolderURL = archiveURL.appendingPathComponent("Own Folder \(index)")
            try makeModPackage(name: "Pears \(index)", in: ownFolderURL)
            keptURLs.append(ownFolderURL.appendingPathComponent("\(ModArchive.containerInfoFileName)/Mine.txt"))
            let otherFolderURL = archiveURL.appendingPathComponent("Other Folder \(index)")
            try makeModPackage(name: "Plums \(index)", in: otherFolderURL)
            keptURLs.append(otherFolderURL.appendingPathComponent(ModArchive.containerInfoFileName))
            for url in keptURLs {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data("mine".utf8).write(to: url)
            }
            let archivedMods = try ModArchive.archivedMods(in: archiveURL)
                .filter { $0.displayName.hasSuffix(" \(index)") }
            XCTAssertEqual(archivedMods.count, 3)

            if restores {
                XCTAssertEqual(try ModLibrary.restoreArchivedMods(archivedMods, into: install).count, 3)
            } else {
                XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods, in: install), 3)
            }

            for url in keptURLs {
                XCTAssertEqual(try? Data(contentsOf: url), Data("mine".utf8), url.path)
            }
        }
    }

    func testAFileThatComesWhileAnEmptyContainerIsDeletedStays() throws {
        let install = try makeInstall()
        let archivedURL = try archiveLongAgo("Apples", in: install)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        let fileManager = LateFileManager(
            lateFileURL: archivedURL.deletingLastPathComponent().appendingPathComponent("My Notes.txt")
        )

        XCTAssertEqual(
            try ModLibrary.deleteArchivedMods(archivedMods, in: install, fileManager: fileManager),
            1
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileManager.lateFileURL.path))
    }

    private func archiveLongAgo(_ name: String, in install: StardewInstall) throws -> URL {
        try ModArchive.archive(
            makeInstalledMod(name: name, in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
    }
}

/// Puts a file in its folder right after listing what is there.
private final class LateFileManager: FileManager, @unchecked Sendable {
    let lateFileURL: URL

    init(lateFileURL: URL) {
        self.lateFileURL = lateFileURL
        super.init()
    }

    override func contentsOfDirectory(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: FileManager.DirectoryEnumerationOptions = []
    ) throws -> [URL] {
        let contents = try super.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: mask)
        if url.lastPathComponent == lateFileURL.deletingLastPathComponent().lastPathComponent {
            try Data().write(to: lateFileURL)
        }
        return contents
    }
}
