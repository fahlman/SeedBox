import XCTest
@testable import SeedBox

@MainActor
final class ModUndoRegistrarTests: SeedBoxTestCase {
    func testUndoRestoresPreviousModStateAndEnablesRedo() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        let mod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Content Patcher" })
        XCTAssertTrue(mod.isEnabled)

        // Perform the disable and register its undo, as the view does. The
        // app relies on the run loop to close undo groups; tests close it
        // explicitly so there is something to undo.
        await viewModel.setMod(mod, enabled: false)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModToggle(
            in: undoManager,
            viewModel: viewModel,
            modID: mod.id,
            restoringTo: true,
            appliedValue: false
        )
        undoManager.endUndoGrouping()
        XCTAssertTrue(undoManager.canUndo)
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), false)

        // Undo re-enables the mod and a redo becomes available.
        undoManager.undo()
        try await waitUntil { installedState(of: "Content Patcher", in: viewModel) == true }
        XCTAssertTrue(undoManager.canRedo)

        // Redo disables it again.
        undoManager.redo()
        try await waitUntil { installedState(of: "Content Patcher", in: viewModel) == false }
        XCTAssertTrue(undoManager.canUndo)
    }

    func testUndoRestoresBulkModStateAsOneAction() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Automate", in: install, folderName: "Automate")
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let changes = await viewModel.setMods(viewModel.state.mods, enabled: false)

        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModToggles(
            in: undoManager,
            viewModel: viewModel,
            changes: changes
        )
        undoManager.endUndoGrouping()

        undoManager.undo()
        try await waitUntil { viewModel.state.mods.allSatisfy(\.isEnabled) }
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        try await waitUntil { viewModel.state.mods.allSatisfy { !$0.isEnabled } }
    }

    func testImmediateRedoWaitsForUndoToFinish() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Automate", in: install, folderName: "Automate")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let mod = try XCTUnwrap(viewModel.state.mods.first)

        await viewModel.setMod(mod, enabled: false)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModToggle(
            in: undoManager,
            viewModel: viewModel,
            modID: mod.id,
            restoringTo: true,
            appliedValue: false
        )
        undoManager.endUndoGrouping()

        undoManager.undo()
        undoManager.redo()
        await viewModel.waitUntilUndoOperationsComplete()

        XCTAssertEqual(installedState(of: "Automate", in: viewModel), false)
        XCTAssertTrue(undoManager.canUndo)
    }

    func testUndoIsSkippedWhenModChangedSinceTheAction() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Automate", in: install, folderName: "Automate")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        let mod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Automate" })

        // Disable, then register undo restoring to enabled.
        await viewModel.setMod(mod, enabled: false)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModToggle(
            in: undoManager,
            viewModel: viewModel,
            modID: mod.id,
            restoringTo: true,
            appliedValue: false
        )
        undoManager.endUndoGrouping()

        // The user re-enables it manually before undoing.
        let disabledMod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Automate" })
        await viewModel.setMod(disabledMod, enabled: true)
        XCTAssertEqual(installedState(of: "Automate", in: viewModel), true)

        // Undo must not clobber the newer state; the mod stays enabled.
        undoManager.undo()
        await viewModel.waitUntilUndoOperationsComplete()
        XCTAssertEqual(installedState(of: "Automate", in: viewModel), true)
        XCTAssertFalse(undoManager.canRedo)
    }

    func testUndoApplyModSetReappliesPreviousSet() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        // Two distinct sets: "All" (nothing disabled) and "None" (all disabled).
        let startSetID = viewModel.state.selectedModSetID
        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        XCTAssertEqual(viewModel.state.selectedModSetID, ModSetStore.noneSetID)
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), false)

        await viewModel.selectModSet(id: ModSetStore.allSetID)
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), true)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetApply(
            in: undoManager,
            viewModel: viewModel,
            previousSetID: ModSetStore.noneSetID,
            appliedSetID: ModSetStore.allSetID
        )
        undoManager.endUndoGrouping()

        // Undo re-applies the "None" set, disabling the mod again.
        undoManager.undo()
        try await waitUntil { viewModel.state.selectedModSetID == ModSetStore.noneSetID }
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), false)
        XCTAssertTrue(undoManager.canRedo)

        // Redo re-applies "All".
        undoManager.redo()
        try await waitUntil { viewModel.state.selectedModSetID == ModSetStore.allSetID }
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), true)

        _ = startSetID
    }

    func testUndoRenameModSetRestoresPreviousName() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await viewModel.createModSet(named: "Favorites")
        let setID = viewModel.state.selectedModSetID

        await viewModel.updateModSet(id: setID, to: ModSetDetails(name: "Keepers"))
        XCTAssertEqual(viewModel.state.modSetSelection.selectedSet?.name, "Keepers")
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetEdit(
            in: undoManager,
            viewModel: viewModel,
            setID: setID,
            previousDetails: ModSetDetails(name: "Favorites"),
            newDetails: ModSetDetails(name: "Keepers")
        )
        undoManager.endUndoGrouping()
        XCTAssertEqual(undoManager.undoActionName, AppStrings.Undo.renameModSet)

        await viewModel.selectModSet(id: ModSetStore.allSetID)

        undoManager.undo()
        try await waitUntil {
            viewModel.state.modSets.first(where: { $0.id == setID })?.name == "Favorites"
        }
        XCTAssertEqual(viewModel.state.selectedModSetID, ModSetStore.allSetID)
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        try await waitUntil {
            viewModel.state.modSets.first(where: { $0.id == setID })?.name == "Keepers"
        }
        XCTAssertEqual(viewModel.state.selectedModSetID, ModSetStore.allSetID)
    }

    func testUndoEditRestoresNameAndBaseTogether() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await viewModel.createModSet(named: "Favorites")
        let setID = viewModel.state.selectedModSetID
        let previous = ModSetDetails(name: "Favorites")
        let edited = ModSetDetails(name: "Keepers", parentID: ModSetStore.noneSetID)
        await viewModel.updateModSet(id: setID, to: edited, ifCurrently: previous)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetEdit(
            in: undoManager,
            viewModel: viewModel,
            setID: setID,
            previousDetails: previous,
            newDetails: edited
        )
        undoManager.endUndoGrouping()
        XCTAssertEqual(undoManager.undoActionName, AppStrings.Undo.editModSet)

        func storedDetails() -> ModSetDetails? {
            viewModel.state.modSets.first { $0.id == setID }?.details
        }
        XCTAssertEqual(storedDetails(), edited)

        undoManager.undo()
        try await waitUntil { storedDetails() == previous }

        undoManager.redo()
        try await waitUntil { storedDetails() == edited }
        XCTAssertEqual(installedState(of: "Content Patcher", in: viewModel), true)
    }

    func testUndoDeleteModSetRestoresItByDefinition() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)

        await viewModel.deleteModSet(favorites)
        XCTAssertFalse(viewModel.state.modSets.contains { $0.id == favorites.id })
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: favorites,
            deleted: true,
            actionName: AppStrings.Undo.deleteModSet
        )
        undoManager.endUndoGrouping()

        // Undo restores the set with its original id and name.
        undoManager.undo()
        try await waitUntil { viewModel.state.modSets.contains { $0.id == favorites.id } }
        XCTAssertEqual(viewModel.state.modSets.first { $0.id == favorites.id }?.name, "Favorites")
        XCTAssertTrue(undoManager.canRedo)

        // Redo deletes it again.
        undoManager.redo()
        try await waitUntil { !viewModel.state.modSets.contains { $0.id == favorites.id } }
    }

    func testDeletingABaseSetKeepsDependentSetsAndUndoRestoresTheLink() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha")
        try makeInstalledMod(name: "Bravo", in: install, folderName: "Bravo")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await viewModel.createModSet(named: "Base")
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        await viewModel.setMod(alpha, enabled: false)
        let base = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        await viewModel.createModSet(named: "Winter", parentID: base.id)
        let winter = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        XCTAssertEqual(winter.parentID, base.id)
        XCTAssertEqual(winter.disabledFolderNames, [])

        func storedWinter() -> ModSet? {
            viewModel.state.modSets.first { $0.id == winter.id }
        }
        func disabledTokensInWinter() throws -> Set<String> {
            let set = try XCTUnwrap(storedWinter())
            return ModSetResolver.resolve(set, in: viewModel.state.modSets).disabledFolderTokens
        }

        let dependents = ModSetResolver.sets(
            directlyInheritingFrom: base.id,
            in: viewModel.state.modSets
        )
        await viewModel.deleteModSet(base)
        XCTAssertFalse(viewModel.state.modSets.contains { $0.id == base.id })
        XCTAssertNil(storedWinter()?.parentID)
        XCTAssertEqual(try disabledTokensInWinter(), ["alpha"])
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: base,
            dependents: dependents,
            deleted: true,
            actionName: AppStrings.Undo.deleteModSet
        )
        undoManager.endUndoGrouping()

        undoManager.undo()
        try await waitUntil { viewModel.state.modSets.contains { $0.id == base.id } }
        XCTAssertEqual(storedWinter(), winter)

        undoManager.redo()
        try await waitUntil { !viewModel.state.modSets.contains { $0.id == base.id } }
        XCTAssertNil(storedWinter()?.parentID)
        XCTAssertEqual(try disabledTokensInWinter(), ["alpha"])
    }

    func testRedoCreateModSetBringsBackItsLaterChanges() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: favorites,
            deleted: false,
            actionName: AppStrings.Undo.createModSet
        )
        undoManager.endUndoGrouping()
        func storedSet(id: ModSet.ID) -> ModSet? {
            viewModel.state.modSets.first { $0.id == id }
        }

        let alpha = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(alpha, enabled: false)
        await viewModel.createModSet(named: "Winter", parentID: favorites.id)
        let winter = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        undoManager.undo()
        try await waitUntil { storedSet(id: favorites.id) == nil }
        undoManager.redo()
        try await waitUntil { storedSet(id: favorites.id) != nil }

        XCTAssertEqual(storedSet(id: favorites.id)?.disabledFolderNames, ["Alpha"])
        XCTAssertEqual(storedSet(id: winter.id)?.parentID, favorites.id)
    }

    func testRedoAfterTwoQuickUndosBringsBackTheSetAsItWasRemoved() async throws {
        let install = try makeInstall()
        for name in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: name, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        await viewModel.createModSet(named: "Favorites")
        let favorites = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: favorites,
            deleted: false,
            actionName: AppStrings.Undo.createModSet
        )
        undoManager.endUndoGrouping()
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        let bravo = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Bravo" })
        await viewModel.setMod(bravo, enabled: false)
        await viewModel.setMod(alpha, enabled: false)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModToggle(
            in: undoManager,
            viewModel: viewModel,
            modID: alpha.id,
            restoringTo: true,
            appliedValue: false
        )
        undoManager.endUndoGrouping()
        func storedFavorites() -> ModSet? {
            viewModel.state.modSets.first { $0.id == favorites.id }
        }

        // The first is still running when the second is registered.
        undoManager.undo()
        undoManager.undo()
        try await waitUntil { storedFavorites() == nil }
        undoManager.redo()
        try await waitUntil { storedFavorites() != nil }

        XCTAssertEqual(storedFavorites()?.disabledFolderNames, ["Bravo"])
    }

    func testUndoCreateModSetDeletesIt() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let createdSetResult = await viewModel.createModSet(named: "Favorites")
        let createdSet = try XCTUnwrap(createdSetResult)

        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: createdSet,
            deleted: false,
            actionName: AppStrings.Undo.createModSet
        )
        undoManager.endUndoGrouping()

        undoManager.undo()
        try await waitUntil { !viewModel.state.modSets.contains { $0.id == createdSet.id } }
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        try await waitUntil { viewModel.state.modSets.contains { $0.id == createdSet.id } }
    }

    func testUndoDuplicateModSetDeletesTheCopy() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await viewModel.createModSet(named: "Favorites")
        await viewModel.duplicateSelectedModSet(named: "Favorites Copy")
        let copy = try XCTUnwrap(viewModel.state.modSetSelection.selectedSet)
        XCTAssertEqual(copy.name, "Favorites Copy")

        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            set: copy,
            deleted: false,
            actionName: AppStrings.Undo.duplicateModSet
        )
        undoManager.endUndoGrouping()

        // Undo removes the duplicate.
        undoManager.undo()
        try await waitUntil { !viewModel.state.modSets.contains { $0.id == copy.id } }
        XCTAssertTrue(undoManager.canRedo)

        // Redo brings the duplicate back.
        undoManager.redo()
        try await waitUntil { viewModel.state.modSets.contains { $0.id == copy.id } }
        XCTAssertEqual(viewModel.state.modSets.first { $0.id == copy.id }?.name, "Favorites Copy")
    }

    func testUndoDeleteModRestoresItFromArchive() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        let mod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Content Patcher" })
        await viewModel.deleteMod(mod)
        XCTAssertFalse(viewModel.state.mods.contains { $0.displayName == "Content Patcher" })
        XCTAssertNotNil(viewModel.state.deletedMod(ModUndoTarget(mod)))

        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModDeletion(
            in: undoManager,
            viewModel: viewModel,
            copy: ModUndoTarget(mod)
        )
        undoManager.endUndoGrouping()

        // Undo restores the archived mod.
        undoManager.undo()
        try await waitUntil { viewModel.state.mods.contains { $0.displayName == "Content Patcher" } }
        XCTAssertTrue(undoManager.canRedo)

        // Redo deletes it again.
        undoManager.redo()
        try await waitUntil { !viewModel.state.mods.contains { $0.displayName == "Content Patcher" } }
    }

    func testDeletingAModThatWasOffCanBeUndone() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install, enabled: false)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let mod = try XCTUnwrap(viewModel.state.mods.first)

        await viewModel.deleteMod(mod)
        XCTAssertNotNil(viewModel.state.deletedMod(ModUndoTarget(mod)))

        await viewModel.restoreDeletedMod(ModUndoTarget(mod))
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": false])
    }

    func testImmediateRedoWaitsForDeletedModRestoreToFinish() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let mod = try XCTUnwrap(viewModel.state.mods.first)

        await viewModel.deleteMod(mod)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModDeletion(
            in: undoManager,
            viewModel: viewModel,
            copy: ModUndoTarget(mod)
        )
        undoManager.endUndoGrouping()

        undoManager.undo()
        undoManager.redo()
        await viewModel.waitUntilUndoOperationsComplete()

        XCTAssertFalse(
            viewModel.state.mods.contains {
                $0.displayName == "Content Patcher"
            }
        )
        XCTAssertTrue(undoManager.canUndo)
    }

    func testUndoRestoreArchivedModReArchivesIt() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Content Patcher", in: install, folderName: "ContentPatcher")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        // Delete then restore the mod, so we have a genuine restore to undo.
        let mod = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Content Patcher" })
        await viewModel.deleteMod(mod)
        let archive = try XCTUnwrap(viewModel.state.archivedMods.first { $0.reason == .deleted })
        await viewModel.restoreArchivedMods([archive])
        XCTAssertTrue(viewModel.state.mods.contains { $0.displayName == "Content Patcher" })
        XCTAssertNotNil(viewModel.state.installedMod(ModUndoTarget(archive)))

        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModRestoration(
            in: undoManager,
            viewModel: viewModel,
            copy: ModUndoTarget(archive)
        )
        undoManager.endUndoGrouping()

        // Undo re-archives the mod (removes it from the install).
        undoManager.undo()
        try await waitUntil { !viewModel.state.mods.contains { $0.displayName == "Content Patcher" } }
        XCTAssertTrue(undoManager.canRedo)

        // Redo restores it again.
        undoManager.redo()
        try await waitUntil { viewModel.state.mods.contains { $0.displayName == "Content Patcher" } }
    }

    func testUndoLeavesACopyInstalledSinceTheDeletion() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, version: "1.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let mod = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.deleteMod(mod)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModDeletion(in: undoManager, viewModel: viewModel, copy: ModUndoTarget(mod))
        undoManager.endUndoGrouping()
        // The same mod, in a folder with another name.
        try makeInstalledMod(
            name: "Alpha",
            in: install,
            folderName: "Alpha 2",
            version: "2.0.0",
            uniqueID: try XCTUnwrap(mod.manifest?.uniqueID)
        )
        await viewModel.refresh()

        undoManager.undo()
        await viewModel.waitUntilUndoOperationsComplete()

        XCTAssertEqual(viewModel.state.mods.map(\.manifest?.version), ["2.0.0"])
        XCTAssertFalse(undoManager.canRedo)
    }

    func testUndoLeavesACopyUpdatedSinceTheRestore() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, version: "1.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        await viewModel.deleteMod(try XCTUnwrap(viewModel.state.mods.first))
        let archive = try XCTUnwrap(viewModel.state.archivedMods.first)
        let restoredMods = await viewModel.restoreArchivedMods([archive])
        let restoredMod = try XCTUnwrap(restoredMods.first)
        undoManager.beginUndoGrouping()
        ModUndoRegistrar.registerModRestoration(in: undoManager, viewModel: viewModel, copy: restoredMod)
        undoManager.endUndoGrouping()
        let updateURL = try makeModPackage(name: "Alpha", in: makeDownloadsDirectory(), version: "2.0.0")
        await addMods(from: [updateURL], to: viewModel)

        undoManager.undo()
        await viewModel.waitUntilUndoOperationsComplete()

        XCTAssertEqual(viewModel.state.mods.map(\.manifest?.version), ["2.0.0"])
        XCTAssertFalse(undoManager.canRedo)
    }

    private func installedState(of displayName: String, in viewModel: ModManagerViewModel) -> Bool? {
        viewModel.state.mods.first { $0.displayName == displayName }?.isEnabled
    }
}
