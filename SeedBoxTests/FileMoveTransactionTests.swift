import XCTest
@testable import SeedBox

final class FileMoveTransactionTests: SeedBoxTestCase {
    func testFailedMoveRollsBackCompletedMovesAndRemovesJournal() throws {
        let sourceA = try makeDirectory(named: "A")
        let sourceB = try makeDirectory(named: "B")
        let destinationA = sourceA.deletingLastPathComponent().appendingPathComponent(".A")
        let destinationB = sourceB.deletingLastPathComponent().appendingPathComponent(".B")
        var moveCount = 0

        XCTAssertThrowsError(
            try FileMoveTransaction.perform(
                [
                    FileMoveOperation(sourceURL: sourceA, destinationURL: destinationA),
                    FileMoveOperation(sourceURL: sourceB, destinationURL: destinationB)
                ],
                context: transactionContext,
                moveItem: { sourceURL, destinationURL in
                    moveCount += 1
                    if moveCount == 2 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
            )
        )

        XCTAssertTrue(FileManager.default.directoryExists(at: sourceA))
        XCTAssertTrue(FileManager.default.directoryExists(at: sourceB))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationA.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationB.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: transactionContext.journalURL.path
        ))
    }

    func testRecoveryReversesMovesCompletedBeforeInterruption() throws {
        let sourceA = try makeDirectory(named: "A")
        let sourceB = try makeDirectory(named: "B")
        let destinationA = sourceA.deletingLastPathComponent().appendingPathComponent(".A")
        let destinationB = sourceB.deletingLastPathComponent().appendingPathComponent(".B")
        let operations = [
            FileMoveOperation(sourceURL: sourceA, destinationURL: destinationA),
            FileMoveOperation(sourceURL: sourceB, destinationURL: destinationB)
        ]
        try FileManager.default.moveItem(at: sourceA, to: destinationA)
        try writeJournal(operations: operations, context: transactionContext)

        try FileMoveTransaction.recoverIfNeeded(context: transactionContext)

        XCTAssertTrue(FileManager.default.directoryExists(at: sourceA))
        XCTAssertTrue(FileManager.default.directoryExists(at: sourceB))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationA.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationB.path))
    }

    func testRecoveryRejectsOperationOutsideApprovedRoots() throws {
        let outsideDirectory = temporaryDirectory.appendingPathComponent("Outside", isDirectory: true)
        let sourceURL = outsideDirectory.appendingPathComponent("Private", isDirectory: true)
        let destinationURL = outsideDirectory.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
            ],
            context: transactionContext
        )

        XCTAssertThrowsError(
            try FileMoveTransaction.recoverIfNeeded(context: transactionContext)
        ) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .unusableRecord)
        }

        XCTAssertTrue(FileManager.default.directoryExists(at: destinationURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
        try assertJournalWasSetAside(for: transactionContext)
    }

    func testRecoveryRefusesReplacementAtCompletedMoveDestination() throws {
        let sourceURL = try makeDirectory(named: "Original")
        let destinationURL = sourceURL
            .deletingLastPathComponent()
            .appendingPathComponent(".Original")
        let operations = [
            FileMoveOperation(
                sourceURL: sourceURL,
                destinationURL: destinationURL
            )
        ]
        try writeJournal(operations: operations, context: transactionContext)
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        try FileManager.default.removeItem(at: destinationURL)
        try FileManager.default.createDirectory(
            at: destinationURL,
            withIntermediateDirectories: false
        )
        let sentinelURL = destinationURL.appendingPathComponent("replacement.txt")
        try Data("replacement".utf8).write(to: sentinelURL)

        XCTAssertThrowsError(
            try FileMoveTransaction.recoverIfNeeded(context: transactionContext)
        ) { error in
            XCTAssertEqual(
                error as? InterruptedMoveError,
                .couldNotUndo(folderPaths: [destinationURL.standardizedFileURL.path])
            )
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinelURL.path))
        try assertJournalWasSetAside(for: transactionContext)
    }

    func testRecoveryIgnoresTheDeviceNumberFromBeforeARestart() throws {
        let sourceURL = try makeDirectory(named: "A")
        let destinationURL = sourceURL.deletingLastPathComponent().appendingPathComponent(".A")
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
            ],
            context: transactionContext,
            // Earlier versions recorded the number.
            recordedDevice: 987_654_321
        )

        try FileMoveTransaction.recoverIfNeeded(context: transactionContext)

        XCTAssertTrue(FileManager.default.directoryExists(at: sourceURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
        XCTAssertFalse(FileMoveTransaction.isUndoPending(context: transactionContext))
    }

    func testRecoveryHasNothingToUndoForAFolderThatNeverMoved() throws {
        let sourceURL = try makeDirectory(named: "A")
        let destinationURL = sourceURL.deletingLastPathComponent().appendingPathComponent(".A")
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
            ],
            context: transactionContext
        )
        // The person put another copy in its place after the crash.
        try FileManager.default.removeItem(at: sourceURL)
        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: false)

        try FileMoveTransaction.recoverIfNeeded(context: transactionContext)

        XCTAssertTrue(FileManager.default.directoryExists(at: sourceURL))
        XCTAssertFalse(FileMoveTransaction.isUndoPending(context: transactionContext))
    }

    func testRecoveryNamesNoFolderThatAnInterruptedUpdateHadNotReached() throws {
        let alphaURL = try makeDirectory(named: "Alpha")
        let bravoURL = try makeDirectory(named: "Bravo")
        let managedURL = alphaURL.deletingLastPathComponent()
        let archivedAlphaURL = managedURL.appendingPathComponent("Archived Alpha")
        let stagedURLs = try ["Staged Alpha", "Staged Bravo"].map { try makeDirectory(named: $0) }
        let markerURL = alphaURL.appendingPathComponent("old.txt")
        try Data("old".utf8).write(to: markerURL)
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: alphaURL, destinationURL: archivedAlphaURL),
                FileMoveOperation(
                    sourceURL: bravoURL,
                    destinationURL: managedURL.appendingPathComponent("Archived Bravo")
                ),
                FileMoveOperation(sourceURL: stagedURLs[0], destinationURL: alphaURL),
                FileMoveOperation(sourceURL: stagedURLs[1], destinationURL: bravoURL)
            ],
            context: transactionContext
        )
        try FileManager.default.moveItem(at: alphaURL, to: archivedAlphaURL)

        try FileMoveTransaction.recoverIfNeeded(context: transactionContext)

        XCTAssertEqual(try Data(contentsOf: markerURL), Data("old".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedAlphaURL.path))
        for url in [bravoURL] + stagedURLs {
            XCTAssertTrue(FileManager.default.directoryExists(at: url))
        }
        XCTAssertFalse(FileMoveTransaction.isUndoPending(context: transactionContext))
    }

    func testRecoveryKeepsTheJournalWhileTryingAgainCouldHelp() throws {
        let sourceURL = try makeDirectory(named: "A")
        let destinationURL = sourceURL.deletingLastPathComponent().appendingPathComponent(".A")
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
            ],
            context: transactionContext
        )

        XCTAssertThrowsError(
            try FileMoveTransaction.recoverIfNeeded(
                context: transactionContext,
                moveItem: { _, _ in throw CocoaError(.fileWriteNoPermission) }
            )
        ) { error in
            XCTAssertEqual(
                error as? InterruptedMoveError,
                .couldNotUndo(folderPaths: [destinationURL.standardizedFileURL.path])
            )
        }
        XCTAssertTrue(FileMoveTransaction.isUndoPending(context: transactionContext))

        try FileMoveTransaction.recoverIfNeeded(context: transactionContext)

        XCTAssertTrue(FileManager.default.directoryExists(at: sourceURL))
        XCTAssertFalse(FileMoveTransaction.isUndoPending(context: transactionContext))
    }

    func testScanShowsModsAfterAnInterruptedMoveLeftBothFolders() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let modURL = try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let archivedURL = install.archivedModsDirectoryURL.appendingPathComponent("Alpha")
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: archivedURL)],
            context: context,
            isBetweenVolumes: true
        )
        // A move to another drive that stopped partway.
        try FileManager.default.createDirectory(at: archivedURL, withIntermediateDirectories: true)

        let firstScan = try ModLibrary.scanWithDiagnostics(install: install)
        let secondScan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(firstScan.mods.map(\.displayName), ["Alpha", "Bravo"])
        let interruptedMove = try XCTUnwrap(firstScan.interruptedMove)
        XCTAssertFalse(interruptedMove.willRetry)
        XCTAssertTrue(interruptedMove.detail.contains(modURL.standardizedFileURL.path))
        XCTAssertTrue(interruptedMove.detail.contains(archivedURL.standardizedFileURL.path))
        XCTAssertEqual(secondScan.mods, firstScan.mods)
        XCTAssertNil(secondScan.interruptedMove)
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))
        try assertJournalWasSetAside(for: context)
    }

    func testScanShowsModsAfterBothFoldersOfAnInterruptedMoveAreGone() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let modURL = try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        try writeJournal(
            operations: [
                FileMoveOperation(
                    sourceURL: modURL,
                    destinationURL: install.modDirectoryURL.appendingPathComponent(".Alpha")
                )
            ],
            context: context
        )
        try FileManager.default.removeItem(at: modURL)

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scan.mods.map(\.displayName), ["Bravo"])
        XCTAssertEqual(scan.interruptedMove?.willRetry, false)
        try assertJournalWasSetAside(for: context)
    }

    func testScanShowsModsWhenTheRecordOfAnInterruptedMoveIsDamaged() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        try makeInstalledMod(name: "Alpha", in: install)
        let archivedURL = try makeExpiredArchive(name: "Bravo", in: install)
        try FileManager.default.createDirectory(
            at: context.journalDirectoryURL,
            withIntermediateDirectories: true
        )
        try Data("not a property list".utf8).write(to: context.journalURL)

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scan.mods.map(\.displayName), ["Alpha"])
        XCTAssertEqual(
            scan.interruptedMove,
            InterruptedMoveIssue(
                detail: AppStrings.Errors.interruptedMoveRecordUnusable,
                willRetry: false
            )
        )
        try assertJournalWasSetAside(for: context)
        // The person was just told to check it.
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))
    }

    func testUndoingAMoveMakesTheFolderAroundTheModAgain() throws {
        let install = try makeInstall()
        let groupURL = install.modDirectoryURL.appendingPathComponent("Group", isDirectory: true)
        let modURL = try makeModPackage(name: "Alpha", in: groupURL)
        let archivedURL = try ModArchive.archive(modURL, into: install, reason: .updated)
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: archivedURL)],
            context: install.fileMoveTransactionContext()
        )
        try FileManager.default.removeItem(at: groupURL)

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertNil(scan.interruptedMove)
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertFalse(
            FileMoveTransaction.isUndoPending(context: install.fileMoveTransactionContext())
        )
    }

    func testAMoveThatAFileBlocksForGoodIsNotRetried() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let groupURL = install.modDirectoryURL.appendingPathComponent("Group", isDirectory: true)
        let modURL = try makeModPackage(name: "Alpha", in: groupURL)
        let archivedURL = try ModArchive.archive(modURL, into: install, reason: .updated)
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: archivedURL)],
            context: context
        )
        try FileManager.default.removeItem(at: groupURL)
        try Data("a file".utf8).write(to: groupURL)

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scan.interruptedMove?.willRetry, false)
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))
        try assertJournalWasSetAside(for: context)
    }

    func testAnUpdateStaysWhenTheVersionItReplacedIsGone() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let modURL = try makeInstalledMod(name: "Alpha", in: install, version: "1.0.0")
        let stagingURL = install.modDirectoryURL.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)test",
            isDirectory: true
        )
        let stagedURL = try makeModPackage(name: "Alpha", in: stagingURL, version: "2.0.0")
        try Data().write(to: stagingURL.appendingPathComponent(".seedbox-staging"))
        let containerURL = try makeFolder(
            install.archivedModsDirectoryURL.appendingPathComponent("Container")
        )
        let archivedURL = containerURL.appendingPathComponent("Alpha")
        try writeJournal(
            operations: [
                FileMoveOperation(sourceURL: modURL, destinationURL: archivedURL),
                FileMoveOperation(sourceURL: stagedURL, destinationURL: modURL)
            ],
            context: context
        )
        // The update finished, but its record is still there.
        try FileManager.default.moveItem(at: modURL, to: archivedURL)
        try FileManager.default.moveItem(at: stagedURL, to: modURL)
        try FileManager.default.removeItem(at: containerURL)

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scan.mods.map(\.manifest?.version), ["2.0.0"])
        XCTAssertEqual(
            scan.interruptedMove,
            InterruptedMoveIssue(
                detail: AppStrings.Errors.interruptedMoveCouldNotBeUndone(
                    folderPaths: [modURL.standardizedFileURL.path]
                ),
                willRetry: false
            )
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagingURL.path))
        try assertJournalWasSetAside(for: context)
    }

    func testAnInstallIsUndoneAfterItsStagingFolderIsGone() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Bravo", in: install)
        let installedURL = try makeInstalledMod(name: "Alpha", in: install)
        let stagingURL = install.modDirectoryURL.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)test",
            isDirectory: true
        )
        try writeJournal(
            operations: [
                FileMoveOperation(
                    sourceURL: stagingURL.appendingPathComponent("0-Alpha"),
                    destinationURL: installedURL
                )
            ],
            context: install.fileMoveTransactionContext()
        )

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertNil(scan.interruptedMove)
        XCTAssertEqual(scan.mods.map(\.displayName), ["Bravo"])
        XCTAssertTrue(scan.invalidFolders.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagingURL.path))
    }

    func testAnUpdateThatCouldNotBeUndoneKeepsTheStagedModsForTheNextScan() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, version: "1.0.0")
        let downloadsURL = try makeDownloadsDirectory()
        let sourceURLs = try ["Alpha", "Bravo"].map {
            try makeModPackage(name: $0, in: downloadsURL, version: "2.0.0")
        }
        var moveCount = 0

        // The old Alpha is archived and the new one is in place. Then every move
        // fails, also the ones that undo those two.
        XCTAssertThrowsError(
            try ModLibrary.installMods(
                from: sourceURLs,
                into: install,
                replacementPolicy: .replaceExisting,
                moveItem: { sourceURL, destinationURL in
                    moveCount += 1
                    if moveCount > 2 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
            )
        )
        XCTAssertTrue(
            FileMoveTransaction.isUndoPending(context: install.fileMoveTransactionContext())
        )

        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertNil(scan.interruptedMove)
        XCTAssertEqual(scan.mods.map(\.displayName), ["Alpha"])
        XCTAssertEqual(scan.mods.map(\.manifest?.version), ["1.0.0"])
        XCTAssertTrue(scan.invalidFolders.isEmpty)
        XCTAssertFalse(
            try FileManager.default.contentsOfDirectory(
                at: install.modDirectoryURL,
                includingPropertiesForKeys: nil
            ).contains(where: ModInstallWorkflow.isStagingDirectory)
        )
    }

    func testScanKeepsStagedModsUntilAnInterruptedInstallIsUndone() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let modsURL = install.modDirectoryURL
        try makeInstalledMod(name: "Bravo", in: install)
        let stagingURL = modsURL.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)test",
            isDirectory: true
        )
        let stagedURL = try makeModPackage(name: "Alpha", in: stagingURL)
        try Data().write(to: stagingURL.appendingPathComponent(".seedbox-staging"))
        let installedURL = modsURL.appendingPathComponent("Alpha")
        try FileManager.default.moveItem(at: stagedURL, to: installedURL)
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: stagedURL, destinationURL: installedURL)],
            context: context
        )
        try setPermissions(0o500, of: modsURL)
        defer {
            try? setPermissions(0o700, of: modsURL)
        }

        let blockedScan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(blockedScan.mods.map(\.displayName), ["Alpha", "Bravo"])
        XCTAssertTrue(blockedScan.invalidFolders.isEmpty)
        XCTAssertEqual(blockedScan.interruptedMove?.willRetry, true)
        XCTAssertTrue(FileManager.default.directoryExists(at: stagingURL))

        try setPermissions(0o700, of: modsURL)
        let scan = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scan.mods.map(\.displayName), ["Bravo"])
        XCTAssertNil(scan.interruptedMove)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagingURL.path))
        XCTAssertFalse(FileMoveTransaction.isUndoPending(context: context))
    }

    func testDeletingAnArchivedModWaitsUntilAnInterruptedMoveIsUndone() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Alpha", in: install)
        // The mod was moved to the archive, and the rest was interrupted.
        let archivedURL = try ModArchive.archive(modURL, into: install, reason: .updated)
        let context = install.fileMoveTransactionContext()
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: archivedURL)],
            context: context
        )
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.map(\.displayName), ["Alpha"])

        XCTAssertThrowsError(try ModLibrary.deleteArchivedMods(archivedMods, in: install)) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .undoPending)
        }

        try FileMoveTransaction.recoverIfNeeded(context: context)
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
    }

    func testPruningKeepsWhatAnInterruptedMoveInAnotherFolderNeeds() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        XCTAssertEqual(install.archivedModsDirectoryURL, otherInstall.archivedModsDirectoryURL)
        let longAgo = Date(timeIntervalSince1970: 0)
        let modURL = try makeInstalledMod(name: "Alpha", in: otherInstall)
        let neededURL = try ModArchive.archive(modURL, into: otherInstall, reason: .updated, date: longAgo)
        let expiredURL = try ModArchive.archive(
            makeInstalledMod(name: "Bravo", in: install),
            into: install,
            reason: .deleted,
            date: longAgo
        )
        let otherContext = otherInstall.fileMoveTransactionContext()
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: neededURL)],
            context: otherContext
        )

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)

        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredURL.path))
        try FileMoveTransaction.recoverIfNeeded(context: otherContext)
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
    }

    /// A record that can't be read may be about any archived copy.
    func testPruningWaitsWhileARecordFromAnotherFolderCannotBeRead() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        let archivedURL = try ModArchive.archive(
            makeInstalledMod(name: "Alpha", in: otherInstall),
            into: otherInstall,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let journalURL = otherInstall.fileMoveTransactionContext().journalURL
        try Data("damaged".utf8).write(to: journalURL)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))

        try FileManager.default.removeItem(at: journalURL)
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    func testACopyThatAnotherFolderNeedsCanBeRestoredButNotDeleted() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        let modURL = try makeInstalledMod(name: "Alpha", in: otherInstall)
        let neededURL = try ModArchive.archive(modURL, into: otherInstall, reason: .updated)
        _ = try ModArchive.archive(makeInstalledMod(name: "Bravo", in: install), into: install, reason: .deleted)
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: neededURL)],
            context: otherInstall.fileMoveTransactionContext()
        )
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(Set(archivedMods.map(\.displayName)), ["Alpha", "Bravo"])

        XCTAssertThrowsError(try ModLibrary.deleteArchivedMods(archivedMods, in: install)) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .neededByOtherFolder(modName: "Alpha"))
        }
        XCTAssertEqual(
            try ModLibrary.deleteArchivedMods(archivedMods.filter { $0.displayName == "Bravo" }, in: install),
            1
        )

        let neededMods = archivedMods.filter { $0.displayName == "Alpha" }
        XCTAssertEqual(try ModLibrary.restoreArchivedMods(neededMods, into: install).count, 1)
        XCTAssertEqual(try ModLibrary.scan(install: install).map(\.displayName), ["Alpha"])
    }

    /// The check can fail as a whole or for one record. Either way it can't say that
    /// a copy isn't needed, so a selection that also has other copies stays whole.
    func testNothingIsDeletedWhileOtherFoldersCannotBeChecked() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        let modURL = try makeInstalledMod(name: "Alpha", in: otherInstall)
        let neededURL = try ModArchive.archive(modURL, into: otherInstall, reason: .updated)
        for name in ["Bravo", "Charlie", "Delta"] {
            _ = try ModArchive.archive(makeInstalledMod(name: name, in: install), into: install, reason: .deleted)
        }
        let otherContext = otherInstall.fileMoveTransactionContext()
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: neededURL)],
            context: otherContext
        )
        func archivedMods(named names: [String]) throws -> [ArchivedModInfo] {
            try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
                .filter { names.contains($0.displayName) }
        }

        for (blockedURL, restoredName) in [
            (otherContext.journalDirectoryURL, "Charlie"),
            (otherContext.journalURL, "Delta")
        ] {
            let selection = try archivedMods(named: ["Alpha", "Bravo"])
            XCTAssertEqual(selection.count, 2)
            try setPermissions(0o000, of: blockedURL)
            defer {
                try? setPermissions(0o700, of: blockedURL)
            }

            XCTAssertThrowsError(try ModLibrary.deleteArchivedMods(selection, in: install)) { error in
                XCTAssertEqual(error as? InterruptedMoveError, .otherFoldersUnknown)
            }
            XCTAssertEqual(try archivedMods(named: ["Alpha", "Bravo"]), selection)
            XCTAssertEqual(
                try ModLibrary.restoreArchivedMods(archivedMods(named: [restoredName]), into: install).count,
                1
            )
        }

        XCTAssertThrowsError(
            try ModLibrary.deleteArchivedMods(archivedMods(named: ["Alpha", "Bravo"]), in: install)
        ) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .neededByOtherFolder(modName: "Alpha"))
        }
        try FileMoveTransaction.recoverIfNeeded(context: otherContext)
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
        XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods(named: ["Bravo"]), in: install), 1)
        XCTAssertEqual(try ModArchive.archivedMods(in: install.archivedModsDirectoryURL), [])
    }

    /// Seed Box never writes a record without a move, so such a record is damaged.
    func testARecordFromAnotherFolderWithoutAMoveKeepsEveryCopy() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        let archivedURL = try ModArchive.archive(
            makeInstalledMod(name: "Alpha", in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        let otherContext = otherInstall.fileMoveTransactionContext()
        try writeJournal(operations: [], context: otherContext)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.count, 1)

        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertThrowsError(try ModLibrary.deleteArchivedMods(archivedMods, in: install)) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .otherFoldersUnknown)
        }
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))

        try FileManager.default.removeItem(at: otherContext.journalURL)
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    /// The message says that this is the way out.
    func testChoosingTheOtherFolderAgainAllowsDeletingAfterItsRecordWasDamaged() throws {
        let otherInstall = try makeInstall()
        let install = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        _ = try ModArchive.archive(makeInstalledMod(name: "Alpha", in: install), into: install, reason: .deleted)
        let otherContext = otherInstall.fileMoveTransactionContext()
        try Data("damaged".utf8).write(to: otherContext.journalURL)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertThrowsError(try ModLibrary.deleteArchivedMods(archivedMods, in: install)) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .otherFoldersUnknown)
        }

        XCTAssertNotNil(try ModLibrary.scanWithDiagnostics(install: otherInstall).interruptedMove)

        try assertJournalWasSetAside(for: otherContext)
        XCTAssertEqual(try ModLibrary.deleteArchivedMods(archivedMods, in: install), 1)
    }

    func testPruningWaitsUntilAnInterruptedMoveIsUndone() throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Alpha", in: install)
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
        // A restore of an expired archive that was interrupted.
        try FileManager.default.moveItem(at: archivedURL, to: modURL)
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: archivedURL, destinationURL: modURL)],
            context: install.fileMoveTransactionContext()
        )

        XCTAssertThrowsError(try ModArchive.pruneExpiredArchives(in: install)) { error in
            XCTAssertEqual(error as? InterruptedMoveError, .undoPending)
        }

        XCTAssertTrue(
            FileManager.default.directoryExists(at: archivedURL.deletingLastPathComponent())
        )

        // The undo puts the mod back in the archive. The person just asked for
        // it, so the cleanup must not delete it right away.
        _ = try ModLibrary.scanWithDiagnostics(install: install)
        XCTAssertEqual(try ModArchive.pruneExpiredArchives(in: install), 0)
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))
    }

    @MainActor
    func testTheCleanupKeepsAnArchivedModThatAnInterruptedRestoreLeft() async throws {
        let install = try makeInstall()
        let archivedURL = try makeExpiredArchive(name: "Alpha", in: install)
        let modURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: archivedURL, destinationURL: modURL)],
            context: install.fileMoveTransactionContext(),
            isBetweenVolumes: true
        )
        // The copy to another drive stopped partway.
        try writeManifest(name: "Alpha", to: makeFolder(modURL))

        let defaults = try makeIsolatedUserDefaults()
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.refresh()

        XCTAssertTrue(FileManager.default.directoryExists(at: archivedURL))
        XCTAssertEqual(
            viewModel.state.archivedMods.map(\.archivedDate),
            [Date(timeIntervalSince1970: 0)]
        )
        // The command counts from the same date as the cleanup.
        XCTAssertFalse(
            ModManagerPresentationState(
                state: viewModel.state,
                searchText: "",
                selectedModIDs: []
            )
            .canPruneExpiredArchives
        )
    }

    @MainActor
    func testAnInterruptedMoveStaysUnderProblemsWhileModsStillShow() async throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Alpha", in: install)
        let disabledURL = install.modDirectoryURL.appendingPathComponent(".Alpha")
        try writeJournal(
            operations: [FileMoveOperation(sourceURL: modURL, destinationURL: disabledURL)],
            context: install.fileMoveTransactionContext(),
            isBetweenVolumes: true
        )
        try writeManifest(name: "Alpha", to: makeFolder(disabledURL))

        let defaults = try makeIsolatedUserDefaults()
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.refresh()

        XCTAssertEqual(viewModel.state.mods.count, 2)
        let issues = viewModel.state.dataStoreIssues.filter {
            $0.title == AppStrings.Problems.interruptedMove
        }
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues.first?.detail.contains(disabledURL.lastPathComponent), true)
    }

    func testModsFolderJournalIsNeverTreatedAsTrustedRecoveryState() throws {
        let install = try makeInstall()
        let outsideDirectory = temporaryDirectory.appendingPathComponent("Outside", isDirectory: true)
        let sourceURL = outsideDirectory.appendingPathComponent("Private", isDirectory: true)
        let destinationURL = outsideDirectory.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)

        struct LegacyJournal: Codable {
            var schemaVersion: Int
            var operations: [FileMoveOperation]
        }
        let data = try PropertyListEncoder().encode(
            LegacyJournal(
                schemaVersion: 1,
                operations: [
                    FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
                ]
            )
        )
        try data.write(
            to: install.modDirectoryURL
                .appendingPathComponent(".seedbox-file-transaction.plist")
        )

        _ = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertTrue(FileManager.default.directoryExists(at: destinationURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
    }

    func testApplyingModSetDoesNotLeavePartialEnabledStates() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let set = ModSet(
            id: "none-for-test",
            name: "None",
            disabledFolderNames: ["Alpha", "Bravo"]
        )
        var moveCount = 0

        XCTAssertThrowsError(
            try ModSetStore.applySet(
                set,
                install: install,
                moveItem: { sourceURL, destinationURL in
                    moveCount += 1
                    if moveCount == 2 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
            )
        )

        XCTAssertTrue(FileManager.default.directoryExists(
            at: install.modDirectoryURL.appendingPathComponent("Alpha")
        ))
        XCTAssertTrue(FileManager.default.directoryExists(
            at: install.modDirectoryURL.appendingPathComponent("Bravo")
        ))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: install.modDirectoryURL.appendingPathComponent(".Alpha").path
        ))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: install.modDirectoryURL.appendingPathComponent(".Bravo").path
        ))
    }

    func testFailedRestoreReturnsInstalledAndArchivedVersionsToOriginalLocations() throws {
        let install = try makeInstall()
        let oldURL = try makeInstalledMod(
            name: "Example",
            in: install,
            version: "1.0.0",
            uniqueID: "Test.Example"
        )
        let archivedOldURL = try ModArchive.archive(
            oldURL,
            into: install,
            reason: .updated
        )
        let currentURL = try makeInstalledMod(
            name: "Example",
            in: install,
            version: "2.0.0",
            uniqueID: "Test.Example"
        )
        let archivedMod = try XCTUnwrap(
            ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
                .first {
                    $0.url.resolvingSymlinksInPath().path
                        == archivedOldURL.resolvingSymlinksInPath().path
                }
        )
        var moveCount = 0

        XCTAssertThrowsError(
            try ModLibrary.restoreArchivedMods(
                [archivedMod],
                into: install,
                moveItem: { sourceURL, destinationURL in
                    moveCount += 1
                    if moveCount == 2 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
            )
        )

        XCTAssertTrue(FileManager.default.directoryExists(at: currentURL))
        XCTAssertTrue(FileManager.default.directoryExists(at: archivedOldURL))
        let currentManifest = ModManifestReader.loadManifest(
            at: currentURL.appendingPathComponent("manifest.json")
        )
        XCTAssertEqual(currentManifest?.version, "2.0.0")
    }

    func testFailedUpdateRestoresInstalledVersionAndRemovesStaging() throws {
        let install = try makeInstall()
        let currentURL = try makeInstalledMod(
            name: "Example",
            in: install,
            version: "1.0.0",
            uniqueID: "Test.Example"
        )
        let downloadsURL = try makeDownloadsDirectory()
        let updateURL = try makeModPackage(
            name: "Example",
            in: downloadsURL,
            version: "2.0.0",
            uniqueID: "Test.Example"
        )
        var moveCount = 0

        XCTAssertThrowsError(
            try ModLibrary.installMods(
                from: [updateURL],
                into: install,
                replacementPolicy: .replaceExisting,
                moveItem: { sourceURL, destinationURL in
                    moveCount += 1
                    if moveCount == 2 {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
            )
        )

        let currentManifest = ModManifestReader.loadManifest(
            at: currentURL.appendingPathComponent("manifest.json")
        )
        XCTAssertEqual(currentManifest?.version, "1.0.0")
        XCTAssertTrue(FileManager.default.directoryExists(at: updateURL))
        let modDirectoryChildren = try FileManager.default.contentsOfDirectory(
            at: install.modDirectoryURL,
            includingPropertiesForKeys: nil
        )
        XCTAssertFalse(modDirectoryChildren.contains {
            $0.lastPathComponent.hasPrefix(ModInstallWorkflow.installStagingDirectoryPrefix)
        })
    }

    private func makeExpiredArchive(name: String, in install: StardewInstall) throws -> URL {
        try ModArchive.archive(
            makeInstalledMod(name: name, in: install),
            into: install,
            reason: .deleted,
            date: Date(timeIntervalSince1970: 0)
        )
    }

    private func makeDirectory(named name: String) throws -> URL {
        let managedDirectory = temporaryDirectory.appendingPathComponent("Managed", isDirectory: true)
        let url = managedDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeFolder(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func setPermissions(_ permissions: Int, of url: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: url.path
        )
    }

    private func assertJournalWasSetAside(
        for context: FileMoveTransactionContext,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        XCTAssertFalse(
            FileMoveTransaction.isUndoPending(context: context),
            file: file,
            line: line
        )
        let recoveredFiles = try FileManager.default.contentsOfDirectory(
            at: context.journalDirectoryURL.appendingPathComponent(RecoveredData.folderName),
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(recoveredFiles.count, 1, file: file, line: line)
    }

    private var transactionContext: FileMoveTransactionContext {
        FileMoveTransactionContext(
            journalDirectoryURL: temporaryDirectory
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("File Transactions", isDirectory: true),
            allowedRootURLs: [
                temporaryDirectory.appendingPathComponent("Managed", isDirectory: true)
            ]
        )
    }

    private func writeJournal(
        operations: [FileMoveOperation],
        context: FileMoveTransactionContext,
        recordedDevice: UInt64? = nil,
        isBetweenVolumes: Bool = false
    ) throws {
        struct TestJournal: Encodable {
            var schemaVersion: Int
            var allowedRootPaths: [String]
            var operations: [TestJournalOperation]
        }

        struct TestIdentity: Encodable {
            var identity: SourceFileIdentity
            var device: UInt64?

            private enum CodingKeys: CodingKey {
                case device
            }

            func encode(to encoder: Encoder) throws {
                try identity.encode(to: encoder)
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encodeIfPresent(device, forKey: .device)
            }
        }

        struct TestJournalOperation: Encodable {
            var operation: FileMoveOperation
            var sourceIdentity: TestIdentity
            var preservesFileIdentity: Bool
        }

        try FileManager.default.createDirectory(
            at: context.journalDirectoryURL,
            withIntermediateDirectories: true
        )
        let data = try PropertyListEncoder().encode(
            TestJournal(
                schemaVersion: 3,
                allowedRootPaths: context.allowedRootPaths,
                operations: try operations.map { operation in
                    let identity = try XCTUnwrap(
                        SourceFileIdentity(url: operation.sourceURL)
                            ?? SourceFileIdentity(url: operation.destinationURL)
                    )
                    return TestJournalOperation(
                        operation: operation,
                        sourceIdentity: TestIdentity(
                            identity: identity,
                            device: recordedDevice
                        ),
                        preservesFileIdentity: !isBetweenVolumes
                    )
                }
            )
        )
        try data.write(to: context.journalURL)
    }
}
