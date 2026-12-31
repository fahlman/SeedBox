import XCTest
@testable import SeedBox

@MainActor
final class ModManagerViewModelTests: SeedBoxTestCase {
    func testOlderServiceSnapshotCannotReplaceNewerWindowState() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        var newerState = viewModel.state
        newerState.revision += 2
        newerState.activityStatus = StatusEvent(severity: .info, message: "newer")
        viewModel.commit(newerState)

        var olderState = newerState
        olderState.revision -= 1
        olderState.activityStatus = StatusEvent(severity: .info, message: "older")
        viewModel.commit(olderState)

        XCTAssertEqual(viewModel.state.revision, newerState.revision)
        XCTAssertEqual(viewModel.state.activityMessage, "newer")
    }

    func testModCommandResolvesCurrentFolderFromStableID() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Example", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.allSetID)
        await viewModel.createModSet(named: "Personal")
        let originalModel = try XCTUnwrap(viewModel.state.mods.first)

        await viewModel.setMod(originalModel, enabled: false)
        XCTAssertFalse(try XCTUnwrap(viewModel.state.mods.first).isEnabled)

        // The model still points to the old folder name. The service must use
        // only its stable ID and resolve the current model from actor state.
        await viewModel.setMod(originalModel, enabled: true)

        XCTAssertTrue(try XCTUnwrap(viewModel.state.mods.first).isEnabled)
        XCTAssertTrue(FileManager.default.directoryExists(
            at: install.modDirectoryURL.appendingPathComponent("Example")
        ))
    }

    func testRepeatedModCommandReportsOnlyTheOperationThatChangedDisk() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Example", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let mod = try XCTUnwrap(viewModel.state.mods.first)

        let firstDidChange = await viewModel.setMod(mod, enabled: false)
        let secondDidChange = await viewModel.setMod(mod, enabled: false)

        XCTAssertTrue(firstDidChange)
        XCTAssertFalse(secondDidChange)
    }

    func testConditionalModCommandDoesNotOverwriteNewerState() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Example", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let mod = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(mod, enabled: false)

        let didChange = await viewModel.setMod(
            id: mod.id,
            enabled: true,
            ifCurrently: true
        )

        XCTAssertFalse(didChange)
        XCTAssertFalse(try XCTUnwrap(viewModel.state.mods.first).isEnabled)
    }

    func testSelectingModSetAppliesStoredModStates() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)
        try makeInstalledMod(name: "Save Backup", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        XCTAssertEqual(viewModel.state.readiness, .ready)
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSetID, ModSetStore.defaultSetID)
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true,
            "Save Backup": true
        ])

        await viewModel.createModSet(named: "All Disabled")
        let allDisabledSetID = viewModel.state.selectedModSetID
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSet?.name, "All Disabled")
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        let saveBackup = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Save Backup" }
        )
        await viewModel.setMod(saveBackup, enabled: false)

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "Save Backup": false
        ])
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, allDisabledSetID)

        await viewModel.selectModSet(id: ModSetStore.defaultSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true,
            "Save Backup": true
        ])
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)

        await viewModel.selectModSet(id: allDisabledSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "Save Backup": false
        ])
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, allDisabledSetID)
    }

    func testUserCreatedSetSavesManualChangesInRealTime() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Personal")
        let personalSetID = viewModel.state.selectedModSetID

        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetCanBeEdited)
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetCanBeDeleted)
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSet?.name, "Personal")

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, personalSetID)
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false
        ])

        let reloadedSets = try ModSetStore.loadSets(
            install: install,
            currentMods: viewModel.state.mods
        )
        let personalSet = try XCTUnwrap(reloadedSets.first { $0.id == personalSetID })
        XCTAssertEqual(personalSet.disabledFolderNames, ["ConsoleCommands"])

        await viewModel.selectModSet(id: personalSetID)
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, personalSetID)
        XCTAssertTrue(viewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false
        ])

        let restoredViewModel = makeViewModel(
            for: install,
            defaults: defaults,
            selectedModSetID: personalSetID
        )
        await restoredViewModel.refresh()
        XCTAssertEqual(restoredViewModel.state.modSetSelection.appliedSetID, personalSetID)
        XCTAssertTrue(restoredViewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertEqual(modEnabledStates(in: restoredViewModel.state.mods), [
            "Console Commands": false
        ])
    }

    func testSelectingStarterSetsAppliesSavedStates() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            enabled: false,
            uniqueID: "SMAPI.SaveBackup"
        )
        try makeInstalledMod(name: "Content Patcher", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.noneSetID)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeEdited)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeDeleted)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": false,
            "Console Commands": false,
            "Save Backup": false
        ])

        await viewModel.selectModSet(id: ModSetStore.defaultSetID)
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.defaultSetID)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeEdited)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeDeleted)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": false,
            "Console Commands": true,
            "Save Backup": true
        ])

        await viewModel.selectModSet(id: ModSetStore.allSetID)
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.allSetID)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeEdited)
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetCanBeDeleted)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": true,
            "Console Commands": true,
            "Save Backup": true
        ])
    }

    func testAppProvidedModSetsCannotBeEditedOrDeletedThroughViewModel() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try makeInstalledMod(name: "Content Patcher", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.defaultSetID)
        let defaultSet = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)

        await viewModel.updateModSet(
            id: defaultSet.id,
            to: ModSetDetails(name: "Renamed", parentID: ModSetStore.noneSetID)
        )
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSet, defaultSet)

        await viewModel.deleteModSet(defaultSet)
        XCTAssertTrue(viewModel.state.modSets.contains { $0.id == ModSetStore.defaultSetID })
        XCTAssertEqual(viewModel.state.selectedModSetID, ModSetStore.defaultSetID)
    }

    func testAddingModToCustomSetInstallsEnabledAndSavesSet() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)
        let newModSourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)
        await viewModel.addMods(from: [newModSourceURL])

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "New Mod": true
        ])
        XCTAssertEqual(
            viewModel.state.pendingSourceCleanupOffer?.sourceURLs.map(\.path),
            [newModSourceURL.path]
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let reloadedSets = try ModSetStore.loadSets(
            install: install,
            currentMods: viewModel.state.mods
        )
        let favoritesSet = try XCTUnwrap(reloadedSets.first { $0.id == favoritesSetID })
        XCTAssertEqual(favoritesSet.disabledFolderNames, ["ConsoleCommands"])
    }

    func testPreparingInvalidZipForImportPreviewReturnsErrorOutcome() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        let invalidZipURL = downloadsURL.appendingPathComponent("NotAMod.zip")
        try Data("not a zip archive".utf8).write(to: invalidZipURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        switch await viewModel.prepareImportPreview(from: [invalidZipURL]) {
        case .success:
            XCTFail("Invalid mod archives should not produce an import preview.")
        case .failure(.failed(let message)):
            XCTAssertTrue(message.contains("Could not preview mods"))
        case .failure(let outcome):
            XCTFail("Expected a recorded preview error, got \(outcome).")
        }
    }

    func testDismissingSourceCleanupOfferKeepsOriginalFile() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        let sourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        let offer = try XCTUnwrap(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertEqual(offer.sourceURLs.map(\.path), [sourceURL.path])

        await viewModel.dismissSourceCleanupOffer()

        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: sourceURL.appendingPathComponent("manifest.json").path
            )
        )
    }

    func testSourceCleanupLeavesReplacementAtOriginalPathInPlace() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        let sourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])
        let offer = try XCTUnwrap(viewModel.state.pendingSourceCleanupOffer)

        try FileManager.default.removeItem(at: sourceURL)
        let replacementContents = Data("unrelated replacement".utf8)
        try replacementContents.write(to: sourceURL)

        await viewModel.moveSourceFilesToTrash(for: offer)

        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertEqual(try Data(contentsOf: sourceURL), replacementContents)
        let cleanupEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(cleanupEntry.action, .sourceFilesMovedToTrash)
        XCTAssertEqual(
            cleanupEntry.details["failure_messages"],
            AppStrings.SourceCleanup.fileChangedSinceImport
        )
    }

    func testRememberingKeepFilesSuppressesFutureCleanupNotifications() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        let sourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        let offer = try XCTUnwrap(viewModel.state.pendingSourceCleanupOffer)
        await viewModel.keepSourceFiles(for: offer, remembersChoice: true)

        let preferences = ModManagerPreferences(defaults: defaults)
        XCTAssertFalse(preferences.moveModFilesToTrashAfterAddingMods)
        XCTAssertTrue(preferences.suppressAddModsSuccessNotification)
        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: sourceURL.appendingPathComponent("manifest.json").path
            )
        )
    }

    func testSuppressedSourceCleanupNotificationKeepsOriginalsWhenMovePreferenceIsOff() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        let preferences = ModManagerPreferences(defaults: defaults)
        preferences.moveModFilesToTrashAfterAddingMods = false
        preferences.suppressAddModsSuccessNotification = true

        let sourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: sourceURL.appendingPathComponent("manifest.json").path
            )
        )
    }

    func testMovePreferenceTrashesOriginalsWithoutPromptWhenNotificationIsSuppressed() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        let preferences = ModManagerPreferences(defaults: defaults)
        preferences.moveModFilesToTrashAfterAddingMods = true
        preferences.suppressAddModsSuccessNotification = true

        let sourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
        let trashedEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(trashedEntry.action, .sourceFilesMovedToTrash)
        let trashedURL = URL(
            fileURLWithPath: try XCTUnwrap(trashedEntry.details["trashed_paths"])
        )
        XCTAssertEqual(trashedURL.lastPathComponent, sourceURL.lastPathComponent)
        assertIsInside(trashedURL, trashDirectory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedURL.path))
    }

    func testOriginalsOfModsThatWereNotImportedStayInPlace() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        let preferences = ModManagerPreferences(defaults: defaults)
        preferences.moveModFilesToTrashAfterAddingMods = true
        // The two are copies of one mod, so the second is left out.
        let sourceURLs = try ["First", "Second"].map { name in
            try makeModPackage(
                name: "\(name) Mod",
                in: downloadsURL.appendingPathComponent(name),
                uniqueID: "Test.Shared"
            )
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        guard case .success(let session) = await viewModel.prepareImportPreview(from: sourceURLs) else {
            return XCTFail("Expected an import preview.")
        }
        await viewModel.addPreviewedMods(session)

        XCTAssertEqual(viewModel.state.mods.map(\.displayName), ["First Mod"])
        XCTAssertEqual(viewModel.state.pendingSourceCleanupOffer?.sourceURLs, [sourceURLs[0]])
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURLs[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURLs[1].path))
    }

    func testAFolderStaysInPlaceWhenOneOfItsModsWasNotImported() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let preferences = ModManagerPreferences(defaults: defaults)
        preferences.moveModFilesToTrashAfterAddingMods = true
        let folderURL = try makeDownloadsDirectory().appendingPathComponent("Two Copies")
        for name in ["First Mod", "Second Mod"] {
            _ = try makeModPackage(name: name, in: folderURL, uniqueID: "Test.Shared")
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        await viewModel.addMods(from: [folderURL])

        XCTAssertEqual(viewModel.state.mods.map(\.displayName), ["First Mod"])
        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folderURL.path))
    }

    func testAFolderThatHoldsMoreThanModsStaysInPlace() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        let preferences = ModManagerPreferences(defaults: defaults)
        preferences.moveModFilesToTrashAfterAddingMods = true
        let modsOnlyURL = downloadsURL.appendingPathComponent("Mods Only")
        _ = try makeModPackage(name: "First Mod", in: modsOnlyURL)
        _ = try makeModPackage(name: "Second Mod", in: modsOnlyURL.appendingPathComponent("More"))
        try Data().write(to: modsOnlyURL.appendingPathComponent(".DS_Store"))
        let mixedURL = downloadsURL.appendingPathComponent("Mixed")
        _ = try makeModPackage(name: "Third Mod", in: mixedURL)
        let photoURL = mixedURL.appendingPathComponent("Trip/Photo.jpg")
        try FileManager.default.createDirectory(
            at: photoURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("photo".utf8).write(to: photoURL)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        await viewModel.addMods(from: [modsOnlyURL, mixedURL])

        XCTAssertEqual(
            Set(viewModel.state.mods.map(\.displayName)),
            ["First Mod", "Second Mod", "Third Mod"]
        )
        XCTAssertEqual(viewModel.state.pendingSourceCleanupOffer?.sourceURLs, [modsOnlyURL])
        XCTAssertFalse(FileManager.default.fileExists(atPath: modsOnlyURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: photoURL.path))
    }

    func testAddingModToAppliedNoneSetInstallsDisabledAndKeepsNoneApplied() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)
        let newModSourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        await viewModel.addMods(from: [newModSourceURL])

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.noneSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "New Mod": false
        ])
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent(".NewMod").path
            )
        )

        let noneSet = try XCTUnwrap(viewModel.state.modSets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertEqual(noneSet.disabledFolderNames, ["ConsoleCommands", "NewMod"])
    }

    func testAddingModToAppliedDefaultSetInstallsDisabledAndKeepsDefaultApplied() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        let newModSourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.defaultSetID)
        await viewModel.addMods(from: [newModSourceURL])

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.defaultSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true,
            "New Mod": false
        ])
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent(".NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let defaultSet = try XCTUnwrap(viewModel.state.modSets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertEqual(defaultSet.disabledFolderNames, ["NewMod"])
    }

    func testAddingAlreadyInstalledModReportsSkippedInstall() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            version: "1.2.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        let sourceURL = try makeModPackage(
            name: "Content Patcher",
            in: downloadsURL,
            version: "1.2.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        XCTAssertEqual(viewModel.state.statusLineMessage, "Content Patcher is already installed.")
        XCTAssertNil(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": true
        ])
        let skippedEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(skippedEntry.action, .modsInstallSkipped)
        XCTAssertEqual(skippedEntry.details["skipped_count"], "1")
        XCTAssertEqual(skippedEntry.details["skipped_mods"], "Content Patcher: already_installed")
    }

    func testAddingNewerInstalledModUpdatesAndArchivesPreviousCopy() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            version: "1.2.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        let sourceURL = try makeModPackage(
            name: "Content Patcher",
            in: downloadsURL,
            version: "1.10.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.addMods(from: [sourceURL])

        let updatedMod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Content Patcher" })
        XCTAssertEqual(updatedMod.versionText, "1.10.0")
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            "Updated Content Patcher from 1.2.0 to 1.10.0. Archived previous copy."
        )
        XCTAssertEqual(
            viewModel.state.pendingSourceCleanupOffer?.sourceURLs.map(\.path),
            [sourceURL.path]
        )
        let updatedEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(updatedEntry.action, .modsUpdated)
        XCTAssertEqual(updatedEntry.details["updated_count"], "1")
        let archivedPath = try XCTUnwrap(updatedEntry.details["archive_paths"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedPath))
    }

    func testDeletingModArchivesRestorableCopy() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        let modURL = try makeInstalledMod(name: "Content Patcher", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        let mod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Content Patcher" })
        await viewModel.deleteMod(mod)

        XCTAssertTrue(viewModel.state.mods.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: modURL.path))
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            "Deleted Content Patcher. Archived a restorable copy."
        )
        let deletedEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(deletedEntry.action, .modDeleted)
        let archivedPath = try XCTUnwrap(deletedEntry.details["archive_path"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedPath))
    }

    func testBulkDisablingAndEnablingModsUpdatesStatesWithSingleSummary() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let modNames = ["Console Commands", "Content Patcher", "Save Backup"]

        for modName in modNames {
            try makeInstalledMod(name: modName, in: install)
        }

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let auditEntryCountBeforeDisable = viewModel.state.auditTrail.recentEntries.count

        await viewModel.setMods(viewModel.state.mods, enabled: false)

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "Content Patcher": false,
            "Save Backup": false
        ])
        XCTAssertEqual(viewModel.state.statusLineMessage, "Disabled 3 mods.")
        XCTAssertEqual(
            viewModel.state.auditTrail.recentEntries.count,
            auditEntryCountBeforeDisable + 1
        )
        let disabledEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(disabledEntry.action, .modDisabled)
        XCTAssertEqual(disabledEntry.subjects.count, 3)

        await viewModel.setMods(viewModel.state.mods, enabled: true)

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true,
            "Content Patcher": true,
            "Save Backup": true
        ])
        XCTAssertEqual(viewModel.state.statusLineMessage, "Enabled 3 mods.")
        let enabledEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(enabledEntry.action, .modEnabled)
        XCTAssertEqual(enabledEntry.subjects.count, 3)
    }

    func testFlagsEnabledModsRequiringNewerSMAPI() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            version: "4.0.0",
            uniqueID: "SMAPI.ConsoleCommands"
        )

        let demandingURL = install.modDirectoryURL.appendingPathComponent("Demanding")
        try FileManager.default.createDirectory(at: demandingURL, withIntermediateDirectories: true)
        try """
        {"Name": "Demanding Mod", "Author": "Test", "Version": "1.0.0", \
        "UniqueID": "Test.Demanding", "MinimumApiVersion": "9.0.0"}
        """.write(
            to: demandingURL.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        XCTAssertEqual(viewModel.state.smapiVersionIssues.map(\.displayName), ["Demanding Mod"])
        XCTAssertTrue(viewModel.state.hasProblems)

        let demandingMod = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Demanding Mod" }
        )
        await viewModel.setMod(demandingMod, enabled: false)

        XCTAssertTrue(viewModel.state.smapiVersionIssues.isEmpty, "Disabled mods aren't flagged.")
    }

    func testResolvingDuplicateGroupKeepsNewestCopyAndArchivesRest() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Alpha", in: install, version: "2.0.0", uniqueID: "Test.Alpha")
        let olderURL = try makeInstalledMod(
            name: "Alpha",
            in: install,
            folderName: "AlphaOld",
            version: "1.0.0",
            uniqueID: "Test.Alpha"
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        let group = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        XCTAssertEqual(group.mods.count, 2)

        await viewModel.resolveDuplicateGroup(id: group.id)

        XCTAssertTrue(viewModel.state.duplicateGroups.isEmpty)
        XCTAssertEqual(viewModel.state.mods.map(\.folderName), ["Alpha"])
        XCTAssertEqual(viewModel.state.mods.first?.versionText, "2.0.0")
        XCTAssertFalse(FileManager.default.fileExists(atPath: olderURL.path))
        XCTAssertEqual(viewModel.state.archivedMods.count, 1)
        XCTAssertEqual(viewModel.state.archivedMods.first?.versionText, "1.0.0")

        let auditEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(auditEntry.action, .duplicatesResolved)
        XCTAssertEqual(auditEntry.details["kept_folder"], "Alpha")
        XCTAssertEqual(auditEntry.details["kept_version"], "2.0.0")
    }

    func testKeepingTheNewestCopyKeepsTheModOn() async throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Alpha",
            in: install,
            enabled: false,
            version: "2.0.0",
            uniqueID: "Test.Alpha"
        )
        try makeInstalledMod(
            name: "Alpha",
            in: install,
            folderName: "AlphaOld",
            version: "1.0.0",
            uniqueID: "Test.Alpha"
        )
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )

        let group = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        await viewModel.resolveDuplicateGroup(id: group.id)

        XCTAssertEqual(viewModel.state.mods.map(\.folderName), ["Alpha"])
        XCTAssertEqual(viewModel.state.mods.map(\.versionText), ["2.0.0"])
        XCTAssertEqual(viewModel.state.mods.map(\.isEnabled), [true])
    }

    func testKeepingTheNewestCopyLeavesTheModOffWhenEveryCopyWasOff() async throws {
        let install = try makeInstall()
        for (folderName, version) in [("Alpha", "2.0.0"), ("AlphaOld", "1.0.0")] {
            try makeInstalledMod(
                name: "Alpha",
                in: install,
                folderName: folderName,
                enabled: false,
                version: version,
                uniqueID: "Test.Alpha"
            )
        }
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )

        let group = try XCTUnwrap(viewModel.state.duplicateGroups.first)
        await viewModel.resolveDuplicateGroup(id: group.id)

        XCTAssertEqual(viewModel.state.mods.map(\.versionText), ["2.0.0"])
        XCTAssertEqual(viewModel.state.mods.map(\.isEnabled), [false])
    }

    func testFailedModSetCreationRecordsErrorSeverityStatus() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Content Patcher", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        await viewModel.createModSet(named: "Favorites")
        XCTAssertEqual(viewModel.state.statusLineSeverity, .info)

        await viewModel.createModSet(named: "Favorites")

        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
        XCTAssertEqual(viewModel.state.statusLineSeverity, .error)
    }

    func testRestoringDeletedModFromHistoryRestoresFolderAndAudits() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        let modURL = try makeInstalledMod(name: "Content Patcher", in: install, version: "1.0.0")
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        XCTAssertTrue(viewModel.state.mods.isEmpty)
        XCTAssertEqual(viewModel.state.archiveSummary.archivedModCount, 1)

        let archivedMod = try XCTUnwrap(viewModel.state.archivedMods.first)
        await viewModel.restoreArchivedMods([archivedMod])

        XCTAssertEqual(viewModel.state.mods.map(\.displayName), ["Content Patcher"])
        XCTAssertEqual(viewModel.state.archiveSummary.archivedModCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ContentPatcher")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let restoredEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(restoredEntry.action, .modRestored)
        XCTAssertEqual(restoredEntry.details["restored_count"], "1")
    }

    func testDeletingArchivedModFromHistoryDeletesFolderAndAudits() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        let modURL = try makeInstalledMod(name: "Content Patcher", in: install, version: "1.0.0")
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted
        )

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let archivedMod = try XCTUnwrap(viewModel.state.archivedMods.first)

        await viewModel.deleteArchivedMods([archivedMod])

        XCTAssertEqual(viewModel.state.archiveSummary.archivedModCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertTrue(viewModel.state.statusLineMessage.contains("Deleted 1 archived mod"))

        let deleteEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(deleteEntry.action, .archivesPruned)
        XCTAssertEqual(deleteEntry.details["source"], "permanent_delete")
        XCTAssertEqual(deleteEntry.details["pruned_count"], "1")
    }

    func testStartupScanAddsClosedAppModToLastAppliedCustomSet() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        let disabledNewModURL = try makeInstalledMod(name: "New Mod", in: install, enabled: false)

        let restoredViewModel = makeViewModel(
            for: install,
            defaults: defaults,
            selectedModSetID: favoritesSetID
        )
        await restoredViewModel.refresh()

        XCTAssertEqual(restoredViewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: restoredViewModel.state.mods), [
            "Console Commands": false,
            "New Mod": true
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: disabledNewModURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let favoritesSet = try XCTUnwrap(
            restoredViewModel.state.modSets.first { $0.id == favoritesSetID }
        )
        XCTAssertEqual(favoritesSet.disabledFolderNames, ["ConsoleCommands"])

        let addedEntry = try XCTUnwrap(restoredViewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(addedEntry.action, .modsAdded)
        XCTAssertEqual(addedEntry.details["source"], "startup_scan")
        XCTAssertEqual(addedEntry.details["installed_state"], "enabled")
    }

    func testStartupScanDisablesClosedAppModWhenNoneSetWasApplied() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.noneSetID)

        let enabledNewModURL = try makeInstalledMod(name: "New Mod", in: install)

        let restoredViewModel = makeViewModel(
            for: install,
            defaults: defaults,
            selectedModSetID: ModSetStore.noneSetID
        )
        await restoredViewModel.refresh()

        XCTAssertEqual(restoredViewModel.state.modSetSelection.appliedSetID, ModSetStore.noneSetID)
        XCTAssertEqual(modEnabledStates(in: restoredViewModel.state.mods), [
            "Console Commands": false,
            "New Mod": false
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: enabledNewModURL.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent(".NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let noneSet = try XCTUnwrap(
            restoredViewModel.state.modSets.first { $0.id == ModSetStore.noneSetID }
        )
        XCTAssertEqual(noneSet.disabledFolderNames, ["ConsoleCommands", "NewMod"])

        let addedEntry = try XCTUnwrap(restoredViewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(addedEntry.action, .modsAdded)
        XCTAssertEqual(addedEntry.details["source"], "startup_scan")
        XCTAssertEqual(addedEntry.details["installed_state"], "disabled")
    }

    func testDeletingSelectedModSetSelectsRemainingSetWithoutApplyingPreset() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            uniqueID: "SMAPI.SaveBackup"
        )
        try makeInstalledMod(name: "Content Patcher", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "All Disabled")

        let allDisabledSet = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        for mod in viewModel.state.mods {
            await viewModel.setMod(mod, enabled: false)
        }

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": false,
            "Console Commands": false,
            "Save Backup": false
        ])

        await viewModel.deleteModSet(allDisabledSet)

        XCTAssertEqual(viewModel.state.selectedModSetID, ModSetStore.allSetID)
        XCTAssertFalse(viewModel.state.modSets.contains { $0.id == allDisabledSet.id })
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Content Patcher": false,
            "Console Commands": false,
            "Save Backup": false
        ])
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetIsApplied)
        XCTAssertNil(viewModel.state.modSetSelection.appliedSetID)
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            "Deleted mod set All Disabled."
        )
    }

    func testRestoresPersistedFolderAndStoredSelectedModSet() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Custom")

        let selectedSetID = viewModel.state.selectedModSetID
        let preferences = ModManagerPreferences(defaults: defaults)
        XCTAssertEqual(preferences.modsDirectoryPath, install.modDirectoryURL.path)

        let restoredViewModel = makeViewModel(
            for: install,
            defaults: defaults,
            selectedModSetID: selectedSetID
        )

        XCTAssertEqual(restoredViewModel.state.modsDirectoryPath, install.modDirectoryURL.path)
        XCTAssertEqual(restoredViewModel.state.selectedModSetID, selectedSetID)

        let freshViewModel = makeViewModel(for: install, defaults: defaults)
        XCTAssertEqual(freshViewModel.state.selectedModSetID, ModSetStore.defaultSetID)
    }

    func testSelectedModSetIsKeptWhileTheModsFolderIsMissing() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Console Commands", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(viewModel.state.modSets.first { $0.name == "Favorites" })
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)

        try FileManager.default.removeItem(at: install.modDirectoryURL)
        await viewModel.refresh()
        XCTAssertTrue(viewModel.state.modSets.isEmpty)
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)

        try makeInstalledMod(name: "Console Commands", in: install)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        XCTAssertTrue(viewModel.state.modSets.contains { $0.id == favorites.id })
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)
    }

    func testSelectedModSetIsKeptWhileTheModSetsCannotBeRead() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Console Commands", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(viewModel.state.modSets.first { $0.name == "Favorites" })

        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o000)
        await viewModel.refresh()
        try setPermissions(0o755)
        XCTAssertTrue(viewModel.state.modSets.isEmpty)
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)

        await viewModel.refresh()
        XCTAssertTrue(viewModel.state.modSets.contains { $0.id == favorites.id })
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)
    }

    func testAuditTrailRecordsModAndModSetActions() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)
        let newModSourceURL = try makeModPackage(name: "New Mod", in: downloadsURL)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        await viewModel.updateModSet(
            id: viewModel.state.selectedModSetID,
            to: ModSetDetails(name: "Keepers")
        )
        await viewModel.addMods(from: [newModSourceURL])

        let newMod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "New Mod" })
        await viewModel.setMod(newMod, enabled: false)

        let keepersSet = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        await viewModel.deleteModSet(keepersSet)

        let entries = try AuditLogStore.loadEntries(from: install.auditLogURL)
        XCTAssertEqual(viewModel.state.auditTrail.logPath, install.auditLogURL.path)
        XCTAssertNil(viewModel.state.auditTrail.lastErrorMessage)
        XCTAssertEqual(viewModel.state.auditTrail.recentEntries, entries)
        XCTAssertEqual(entries.map(\.action), [
            .modsFolderSelected,
            .modSetCreated,
            .modSetRenamed,
            .modsAdded,
            .modDisabled,
            .modSetDeleted
        ])

        let addedEntry = try XCTUnwrap(entries.first { $0.action == .modsAdded })
        XCTAssertEqual(addedEntry.subjects.map(\.name), ["New Mod"])
        XCTAssertEqual(addedEntry.details["installed_state"], "enabled")

        let renamedEntry = try XCTUnwrap(entries.first { $0.action == .modSetRenamed })
        XCTAssertEqual(renamedEntry.details["old_name"], "Favorites")
        XCTAssertEqual(renamedEntry.details["new_name"], "Keepers")
        XCTAssertEqual(viewModel.state.activityMessage, "")
        XCTAssertEqual(viewModel.state.statusLineMessage, entries.last?.summary)
    }

    func testAuditTrailReloadsFromPersistentLog() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")

        let persistedEntries = try AuditLogStore.loadEntries(from: install.auditLogURL)
        XCTAssertEqual(persistedEntries.map(\.action), [
            .modsFolderSelected,
            .modSetCreated
        ])

        let restoredViewModel = makeViewModel(for: install, defaults: defaults)
        await restoredViewModel.refresh()

        XCTAssertEqual(restoredViewModel.state.auditTrail.logPath, install.auditLogURL.path)
        XCTAssertEqual(restoredViewModel.state.auditTrail.recentEntries, persistedEntries)
        XCTAssertNil(restoredViewModel.state.auditTrail.lastErrorMessage)
    }

    func testFolderThatCannotBeOpenedKeepsItsSavedPermission() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let bookmarkKey = "stardewFolderBookmarkData"
        let savedPermission = Data("can't be resolved".utf8)
        defaults.set(savedPermission, forKey: bookmarkKey)

        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.refresh()

        XCTAssertEqual(viewModel.state.readiness, .needsFolderAccess)
        XCTAssertEqual(defaults.data(forKey: bookmarkKey), savedPermission)

        await viewModel.chooseModsFolder(install.modDirectoryURL)
        XCTAssertEqual(viewModel.state.readiness, .ready)
        XCTAssertNotEqual(defaults.data(forKey: bookmarkKey), savedPermission)
    }

    func testNewAndRestoredViewModelsUseOnlyTheirOwnFolders() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        let newViewModel = makeViewModel(for: install, defaults: defaults)
        XCTAssertFalse(newViewModel.state.hasSavedFolderAccess)
        assertIsInside(newViewModel.install.modDirectoryURL, temporaryDirectory)
        assertIsInside(newViewModel.install.modSetDirectoryURL, temporaryDirectory)

        await newViewModel.chooseModsFolder(install.modDirectoryURL)
        let restoredViewModel = makeViewModel(for: install, defaults: defaults)
        XCTAssertTrue(restoredViewModel.state.hasSavedFolderAccess)
        assertSameFileURL(restoredViewModel.install.modDirectoryURL, install.modDirectoryURL)
        assertIsInside(restoredViewModel.install.modSetDirectoryURL, temporaryDirectory)
    }

    func testNewViewModelLooksForTheGameInItsOwnFolders() throws {
        let install = try makeInstall()
        let gogModsDirectory = makeFolders(for: install).applicationsDirectory
            .appendingPathComponent("Stardew Valley.app/Contents/MacOS/Mods", isDirectory: true)
        try FileManager.default.createDirectory(
            at: gogModsDirectory,
            withIntermediateDirectories: true
        )

        let viewModel = makeViewModel(for: install, defaults: try makeIsolatedUserDefaults())

        assertSameFileURL(viewModel.install.modDirectoryURL, gogModsDirectory)
    }

    func testObservedFolderChangeRefreshesModsAndShowsNotification() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let monitor = SpyModsFolderMonitor()
        let notifier = SpyModFolderChangeNotifier()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: monitor,
            folderChangeNotifier: notifier
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        XCTAssertEqual(monitor.watchedPath, install.modDirectoryURL.standardizedFileURL.resolvingSymlinksInPath().path)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true
        ])

        try makeInstalledMod(name: "Save Backup", in: install)

        monitor.simulateChange()
        try await waitUntil {
            viewModel.state.mods.contains { $0.displayName == "Save Backup" }
        }

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": true,
            "Save Backup": true
        ])
        let noneSet = try XCTUnwrap(viewModel.state.modSets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertEqual(noneSet.disabledFolderNames, ["ConsoleCommands", "SaveBackup"])
        XCTAssertEqual(viewModel.state.statusLineMessage, "Added 1 mod folder.")
        let addedEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(addedEntry.action, .modsAdded)
        XCTAssertEqual(addedEntry.details["source"], "watched_folder")
        XCTAssertEqual(addedEntry.details["installed_state"], "enabled")
        XCTAssertEqual(notifier.notificationCount, 1)
    }

    func testActiveSetRemembersAModThatGoesMissingAndComesBack() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        await viewModel.setMod(alpha, enabled: false)

        try FileManager.default.removeItem(
            at: install.modDirectoryURL.appendingPathComponent(".Alpha")
        )
        await viewModel.refresh()

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        let bravo = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Bravo" })
        await viewModel.setMod(bravo, enabled: false)
        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.disabledFolderNames,
            ["Alpha", "Bravo"]
        )

        // The game's own reinstall brings mods back switched on.
        try makeInstalledMod(name: "Alpha", in: install)
        await viewModel.refresh()

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": false,
            "Bravo": false
        ])
    }

    func testChangingAModInAnotherModsFolderKeepsChoicesForTheFirst() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let otherModsDirectory = temporaryDirectory
            .appendingPathComponent("Other Game", isDirectory: true)
            .appendingPathComponent(StardewInstall.modFolderName, isDirectory: true)
        try makeModPackage(name: "Bravo", in: otherModsDirectory)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID
        let alpha = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(alpha, enabled: false)

        await viewModel.chooseModsFolder(otherModsDirectory)
        XCTAssertEqual(viewModel.state.selectedModSetID, favoritesSetID)
        let bravo = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(bravo, enabled: false)

        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.disabledFolderNames,
            ["Alpha", "Bravo"]
        )
    }

    /// No Mods lists only the installed mods, so a set based on it has to
    /// remember by itself what it turns on.
    func testSetBasedOnNoModsKeepsAModOnWhileItIsMissing() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let alphaURL = try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites", parentID: ModSetStore.noneSetID)
        let favoritesSetID = viewModel.state.selectedModSetID

        try FileManager.default.removeItem(at: alphaURL)
        await viewModel.refresh()
        let bravo = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Bravo" })
        await viewModel.setMod(bravo, enabled: false)
        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.enabledFolderNames,
            ["Alpha"]
        )

        try makeInstalledMod(name: "Alpha", in: install)
        await viewModel.refresh()

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true,
            "Bravo": false
        ])
    }

    func testSetBasedOnNoModsKeepsItsModsOnInAnotherModsFolder() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let otherModsDirectory = temporaryDirectory
            .appendingPathComponent("Other Game", isDirectory: true)
            .appendingPathComponent(StardewInstall.modFolderName, isDirectory: true)
        try makeModPackage(name: "Bravo", in: otherModsDirectory)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites", parentID: ModSetStore.noneSetID)
        let favoritesSetID = viewModel.state.selectedModSetID

        await viewModel.chooseModsFolder(otherModsDirectory)
        XCTAssertEqual(viewModel.state.selectedModSetID, favoritesSetID)
        let bravo = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(bravo, enabled: false)

        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.enabledFolderNames,
            ["Alpha"]
        )
    }

    /// A mod put in the Mods folder outside Seed Box can't be told from one the
    /// set had left off, so it follows the set. Adding it in Seed Box turns it on.
    func testSetBasedOnNoModsTurnsOnOnlyModsAddedInSeedBox() async throws {
        let install = try makeInstall()
        let downloadsURL = try makeDownloadsDirectory()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites", parentID: ModSetStore.noneSetID)
        let favoritesSetID = viewModel.state.selectedModSetID

        try makeInstalledMod(name: "Bravo", in: install)
        await viewModel.refresh()
        await viewModel.addMods(from: [try makeModPackage(name: "Charlie", in: downloadsURL)])

        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true,
            "Bravo": false,
            "Charlie": true
        ])
    }

    func testSetThatIsNotAppliedKeepsItsChoiceForAModThatComesBack() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let bravoURL = try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        await viewModel.setMod(alpha, enabled: false)

        // Turning Bravo off in the Finder leaves the set selected, not applied.
        try FileManager.default.moveItem(
            at: bravoURL,
            to: install.modDirectoryURL.appendingPathComponent(".Bravo")
        )
        let alphaURL = install.modDirectoryURL.appendingPathComponent(".Alpha")
        let movedAlphaURL = temporaryDirectory.appendingPathComponent("Moved Alpha")
        try FileManager.default.moveItem(at: alphaURL, to: movedAlphaURL)
        await viewModel.refresh()
        XCTAssertFalse(viewModel.state.modSetSelection.selectedSetIsApplied)

        try FileManager.default.moveItem(at: movedAlphaURL, to: alphaURL)
        await viewModel.refresh()

        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.disabledFolderNames,
            ["Alpha"]
        )
    }

    func testAppliedSetStaysInUseWhenAModComesBackWhileAnotherSetIsSelected() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        await viewModel.setMod(alpha, enabled: false)
        try FileManager.default.removeItem(
            at: install.modDirectoryURL.appendingPathComponent(".Alpha")
        )
        await viewModel.refresh()

        var state = viewModel.state
        state.selectedModSetID = ModSetStore.allSetID
        let service = makeService(defaults: defaults, install: install, initialState: state)
        try makeInstalledMod(name: "Alpha", in: install)
        let (reconciledState, _) = await service.reconcileObservedModsFolderChange()

        XCTAssertEqual(reconciledState.selectedModSetID, ModSetStore.allSetID)
        XCTAssertEqual(reconciledState.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: reconciledState.mods), [
            "Alpha": false,
            "Bravo": true
        ])
    }

    /// Seed Box found the mod by itself, so nobody is waiting for an answer.
    func testAFailureWhileFollowingTheModsFolderShowsNothing() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let service = makeService(defaults: defaults, install: install, initialState: viewModel.state)
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o500)
        defer {
            try? setPermissions(0o755)
        }
        try makeInstalledMod(name: "Bravo", in: install)

        let (state, _) = await service.reconcileObservedModsFolderChange()

        XCTAssertEqual(state.mods.map(\.displayName).sorted(), ["Alpha", "Bravo"])
        let summary = try XCTUnwrap(state.auditTrail.recentEntries.last).summary
        XCTAssertTrue(summary.hasPrefix(AppStrings.Status.couldNotSaveModSet("")), summary)
        XCTAssertNil(state.pendingActionNotice)
    }

    func testObservedAddedModIsEnabledAndSavedIntoCustomSet() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let favoritesSetID = viewModel.state.selectedModSetID

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        let disabledNewModURL = try makeInstalledMod(name: "New Mod", in: install, enabled: false)

        let service = makeService(defaults: defaults, install: install, initialState: viewModel.state)
        let (reconciledState, didObserveExternalChange) = await service.reconcileObservedModsFolderChange()

        XCTAssertTrue(didObserveExternalChange)
        XCTAssertEqual(reconciledState.modSetSelection.appliedSetID, favoritesSetID)
        XCTAssertEqual(modEnabledStates(in: reconciledState.mods), [
            "Console Commands": false,
            "New Mod": true
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: disabledNewModURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let favoritesSet = try XCTUnwrap(reconciledState.modSets.first { $0.id == favoritesSetID })
        XCTAssertEqual(favoritesSet.disabledFolderNames, ["ConsoleCommands"])

        let addedEntry = try XCTUnwrap(reconciledState.auditTrail.recentEntries.last)
        XCTAssertEqual(addedEntry.action, .modsAdded)
        XCTAssertEqual(addedEntry.details["source"], "watched_folder")
        XCTAssertEqual(addedEntry.details["installed_state"], "enabled")
    }

    /// All is selected, because a user's own set would keep the choice by itself.
    func testModsStayOffAfterTheModsFolderCouldNotBeRead() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let monitor = SpyModsFolderMonitor()
        for name in ["Console Commands", "Save Backup"] {
            try makeInstalledMod(name: name, in: install)
        }
        let viewModel = makeViewModel(for: install, defaults: defaults, modsFolderMonitor: monitor)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.selectModSet(id: ModSetStore.allSetID)
        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        try setPermissions(0o000)
        await viewModel.refreshAfterActivation()
        try setPermissions(0o755)
        XCTAssertFalse(viewModel.state.hasLoadedMods)
        XCTAssertTrue(viewModel.state.readiness.canManageMods)

        monitor.simulateChange()
        try await waitUntil {
            viewModel.state.hasLoadedMods
        }

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "Save Backup": true
        ])
        XCTAssertNil(viewModel.state.appliedModSetID)
    }

    /// After a failed read no mods are listed. The sets must not be made, applied,
    /// or exported as if none were installed.
    func testModSetsAreNotUsedWithoutTheModsThatAFailedReadLeftOut() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Console Commands", in: install)
        try makeInstalledMod(name: "Automate", in: install)
        try makeInstalledMod(name: "Chests", in: install, enabled: false)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        func failToReadTheMods() async throws {
            try setPermissions(0o000)
            await viewModel.refreshAfterActivation()
            XCTAssertFalse(viewModel.state.hasLoadedMods)
        }
        defer {
            try? setPermissions(0o755)
        }

        try await failToReadTheMods()
        let setIDs = viewModel.state.modSets.map(\.id)
        let unmadeSet = await viewModel.createModSet(named: "Unmade")
        XCTAssertNil(unmadeSet)
        XCTAssertEqual(viewModel.state.modSets.map(\.id), setIDs)
        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
        XCTAssertNil(try viewModel.exportableSelectedModSet())

        try setPermissions(0o755)
        let currentSet = await viewModel.createModSet(named: "Current")
        XCTAssertEqual(currentSet?.disabledFolderNames, ["Chests"])

        try await failToReadTheMods()
        try setPermissions(0o755)
        await viewModel.selectModSet(id: ModSetStore.defaultSetID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Automate": false,
            "Chests": false,
            "Console Commands": true
        ])
        XCTAssertEqual(viewModel.state.appliedModSetID, ModSetStore.defaultSetID)

        try await failToReadTheMods()
        try setPermissions(0o755)
        let copiedSet = await viewModel.duplicateSelectedModSet(named: "Copy of Default")
        XCTAssertEqual(copiedSet?.disabledFolderNames, ["Automate", "Chests"])
    }

    /// What a change did is told by comparing the lists before and after it.
    func testChangesAreToldApartFromWhatAFailedReadLeftOut() async throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Alpha", in: install, version: "1.0.0")
        _ = try ModArchive.archive(modURL, into: install, reason: .updated)
        try makeInstalledMod(name: "Alpha", in: install, version: "2.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let archivedMod = try XCTUnwrap(viewModel.state.archivedMods.first)
        func setPermissions(_ permissions: Int, of url: URL) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: url.path
            )
        }
        defer {
            try? setPermissions(0o755, of: install.modDirectoryURL)
            try? setPermissions(0o755, of: install.modSetDirectoryURL)
        }

        try setPermissions(0o000, of: install.modDirectoryURL)
        await viewModel.refreshAfterActivation()
        let modsMessage = viewModel.state.statusLineMessage
        try setPermissions(0o000, of: install.modSetDirectoryURL)
        await viewModel.createModSet(named: "Unmade")
        XCTAssertFalse(modsMessage.isEmpty)
        XCTAssertEqual(viewModel.state.statusLineMessage, modsMessage)
        XCTAssertTrue(viewModel.state.modSets.isEmpty)

        try setPermissions(0o755, of: install.modSetDirectoryURL)
        try setPermissions(0o755, of: install.modDirectoryURL)
        let addedSet = await viewModel.createModSet(named: "Winter")
        XCTAssertEqual(addedSet?.name, "Winter")

        // Undo deletes what restoring added, but the mod was already installed.
        try setPermissions(0o000, of: install.modDirectoryURL)
        await viewModel.refreshAfterActivation()
        try setPermissions(0o755, of: install.modDirectoryURL)
        let addedMods = await viewModel.restoreArchivedMods([archivedMod])
        XCTAssertTrue(addedMods.isEmpty)
        XCTAssertEqual(viewModel.state.mods.map(\.versionText), ["1.0.0"])

        // The message that a read failed goes away with the next good one.
        let reads = [viewModel.refresh, viewModel.refreshAfterActivation]
        for read in reads {
            try setPermissions(0o000, of: install.modDirectoryURL)
            await read()
            XCTAssertEqual(viewModel.state.statusLineMessage, modsMessage)
            try setPermissions(0o755, of: install.modDirectoryURL)
            await read()
            XCTAssertEqual(
                viewModel.state.statusLineMessage,
                AppStrings.Status.modsFolderChangedRefreshed
            )
        }
    }

    /// The change is what differs from the mods the guard has just read, not from
    /// the empty list that a failed read left. The selected set isn't applied here,
    /// so what is on in the folder isn't what the set asks for.
    func testResolvingDuplicatesAfterAFailedReadKeepsTheSelectedSetsChoices() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha 1", version: "1.0.0")
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha 2", version: "2.0.0")
        let bravoURL = try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let createdSet = await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(createdSet)
        // Bravo is turned off in Finder, which doesn't change the set.
        try FileManager.default.moveItem(
            at: bravoURL,
            to: install.modDirectoryURL.appendingPathComponent(".Bravo")
        )
        await viewModel.refresh()
        XCTAssertEqual(viewModel.state.selectedModSetID, favorites.id)
        XCTAssertNil(viewModel.state.appliedModSetID)
        let group = try XCTUnwrap(viewModel.state.duplicateGroups.first)

        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        try setPermissions(0o000)
        defer {
            try? setPermissions(0o755)
        }
        await viewModel.refreshAfterActivation()
        XCTAssertFalse(viewModel.state.hasLoadedMods)
        try setPermissions(0o755)
        await viewModel.resolveDuplicateGroup(id: group.id)

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": true, "Bravo": false])
        XCTAssertEqual(
            viewModel.state.modSets.first { $0.id == favorites.id }?.disabledFolderNames,
            []
        )
    }

    /// The last-read mods belong to the folder they were read from.
    /// The new one's mods may not be read yet.
    func testChoosingAnotherFolderForgetsTheModsLastRead() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Automate", in: install)
        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        let preferences = ModManagerPreferences(defaults: defaults)
        XCTAssertEqual(preferences.lastKnownModFolderTokens.count, 1)
        XCTAssertEqual(preferences.lastAppliedModSetID, ModSetStore.noneSetID)

        var state = viewModel.state
        state.mods = []
        state.hasLoadedMods = false
        preferences.save(state)
        XCTAssertTrue(preferences.hasLastKnownModFolderTokens)

        state.modsDirectoryPath = temporaryDirectory.appendingPathComponent("Other Game/Mods").path
        preferences.save(state)
        XCTAssertFalse(preferences.hasLastKnownModFolderTokens)
        XCTAssertNil(preferences.lastAppliedModSetID)
    }

    func testActivationReconcilesAModBeforeTheWatcherReportsIt() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Console Commands", in: install)
        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.selectModSet(id: ModSetStore.noneSetID)

        try makeInstalledMod(name: "New Mod", in: install)
        await viewModel.refreshAfterActivation()

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Console Commands": false,
            "New Mod": false
        ])
        XCTAssertEqual(viewModel.state.modSetSelection.appliedSetID, ModSetStore.noneSetID)
        XCTAssertEqual(viewModel.state.auditTrail.recentEntries.last?.action, .modsAdded)
    }

    func testObservedAddedModIsDisabledWhenNoneSetIsApplied() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.selectModSet(id: ModSetStore.noneSetID)

        let enabledNewModURL = try makeInstalledMod(name: "New Mod", in: install)

        let service = makeService(defaults: defaults, install: install, initialState: viewModel.state)
        let (reconciledState, didObserveExternalChange) = await service.reconcileObservedModsFolderChange()

        XCTAssertTrue(didObserveExternalChange)
        XCTAssertEqual(reconciledState.modSetSelection.appliedSetID, ModSetStore.noneSetID)
        XCTAssertEqual(modEnabledStates(in: reconciledState.mods), [
            "Console Commands": false,
            "New Mod": false
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: enabledNewModURL.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent(".NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )

        let noneSet = try XCTUnwrap(reconciledState.modSets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertEqual(noneSet.disabledFolderNames, ["ConsoleCommands", "NewMod"])

        let addedEntry = try XCTUnwrap(reconciledState.auditTrail.recentEntries.last)
        XCTAssertEqual(addedEntry.action, .modsAdded)
        XCTAssertEqual(addedEntry.details["source"], "watched_folder")
        XCTAssertEqual(addedEntry.details["installed_state"], "disabled")
    }

    func testAppInitiatedFolderChangeDoesNotShowFolderChangeNotification() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let monitor = SpyModsFolderMonitor()
        let notifier = SpyModFolderChangeNotifier()

        try makeInstalledMod(name: "Console Commands", in: install)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: monitor,
            folderChangeNotifier: notifier
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        let consoleCommands = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Console Commands" }
        )
        await viewModel.setMod(consoleCommands, enabled: false)

        monitor.simulateChange()
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(notifier.notificationCount, 0)
    }

    private func makeService(
        defaults: UserDefaults,
        install: StardewInstall,
        initialState: ModManagerState
    ) -> ModManagerService {
        let folderAccess = SecurityScopedFolderAccess(defaults: defaults)
        let stateStore = ModManagerStateStore(
            folderAccess: folderAccess,
            folders: makeFolders(for: install),
            preferences: ModManagerPreferences(defaults: defaults)
        )
        return ModManagerService(
            folderAccess: folderAccess,
            smapiLogFolderAccess: SecurityScopedFolderAccess(
                defaults: defaults,
                bookmarkKey: "smapiLogFolderBookmarkData"
            ),
            stateStore: stateStore,
            initialState: initialState,
            folders: makeFolders(for: install),
            sourceFileTrash: makeSourceFileTrash(),
            updateChecker: UnexpectedModUpdateChecker()
        )
    }

}
