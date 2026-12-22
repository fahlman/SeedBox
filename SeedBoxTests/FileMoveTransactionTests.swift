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

    func testAMoveThatStopsWithBothFoldersIsNamedAndStaysPending() throws {
        let sourceURL = try makeDirectory(named: "A").standardizedFileURL
        let destinationURL = sourceURL.deletingLastPathComponent().appendingPathComponent(".A")

        XCTAssertThrowsError(
            try FileMoveTransaction.perform(
                [FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)],
                context: transactionContext,
                // A move to another disk copies the folder and then deletes it.
                moveItem: { sourceURL, destinationURL in
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                    throw CocoaError(.fileWriteNoPermission)
                }
            )
        ) { error in
            for url in [sourceURL, destinationURL] {
                XCTAssertTrue(error.localizedDescription.contains(url.path))
            }
        }
        XCTAssertTrue(FileMoveTransaction.isUndoPending(context: transactionContext))
        XCTAssertTrue(FileManager.default.directoryExists(at: sourceURL))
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
    }

    func testScanKeepsStagedModsUntilAnInterruptedInstallIsUndone() throws {
        let install = try makeInstall()
        let context = install.fileMoveTransactionContext()
        let modsURL = install.modDirectoryURL
        try makeInstalledMod(name: "Bravo", in: install)
        let stagingURL = modsURL.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)\(UUID().uuidString)",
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
                in: [set],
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
        let preview = try ModLibrary.previewImport(from: [updateURL], into: install)
        var moveCount = 0

        XCTAssertThrowsError(
            try ModLibrary.installPreview(
                preview,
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
