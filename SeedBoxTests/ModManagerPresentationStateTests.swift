import XCTest
@testable import SeedBox

final class ModManagerPresentationStateTests: SeedBoxTestCase {
    func testFiltersAndSelectsModsUsingDependencyGraph() throws {
        let install = try makeInstall()
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent(".ContentPatcher")
        let expandedURL = install.modDirectoryURL.appendingPathComponent("StardewValleyExpanded")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: expandedURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: contentPatcherURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Stardew Valley Expanded",
            to: expandedURL,
            uniqueID: "FlashShifter.StardewValleyExpandedCP",
            contentPackForUniqueID: "Pathoschild.ContentPatcher"
        )

        let mods = try ModLibrary.scan(install: install)
        let expandedMod = try XCTUnwrap(mods.first { $0.displayName == "Stardew Valley Expanded" })
        let userSet = ModSetStore.snapshotSet(
            id: "favorites",
            name: "Favorites",
            from: mods
        )
        var state = makeState(install: install, mods: mods, modSets: [userSet])
        state.selectedModSetID = userSet.id
        state.appliedModSetID = userSet.id
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "dependency:disabled",
            selectedModIDs: [expandedMod.id]
        )

        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Stardew Valley Expanded"])
        XCTAssertEqual(presentationState.selection.mod?.displayName, "Stardew Valley Expanded")
        XCTAssertEqual(presentationState.selection.dependencyStatuses.map(\.displayName), ["Content Patcher"])
        XCTAssertTrue(presentationState.canManageMods)
        XCTAssertTrue(presentationState.canShowDisplayedModStates)
        XCTAssertTrue(presentationState.canEditDisplayedModStates)
        XCTAssertTrue(presentationState.canRevealSelectedMod)
        XCTAssertTrue(presentationState.canDeleteSelectedMod)
        XCTAssertTrue(presentationState.canShowModInspector)
        XCTAssertTrue(presentationState.canShowProblems)
    }

    func testSelectionDerivedStateRequiresExactlyOneVisibleMod() throws {
        let install = try makeInstall()
        let firstURL = install.modDirectoryURL.appendingPathComponent("FirstMod")
        let secondURL = install.modDirectoryURL.appendingPathComponent("SecondMod")

        try FileManager.default.createDirectory(at: firstURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondURL, withIntermediateDirectories: true)
        try writeManifest(name: "First Mod", to: firstURL)
        try writeManifest(name: "Second Mod", to: secondURL)

        let mods = try ModLibrary.scan(install: install)
        let state = makeState(install: install, mods: mods)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "First",
            selectedModIDs: Set(mods.map(\.id))
        )

        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["First Mod"])
        XCTAssertNil(presentationState.selection.mod)
        XCTAssertFalse(presentationState.canRevealSelectedMod)
        XCTAssertFalse(presentationState.canDeleteSelectedMod)
        XCTAssertFalse(presentationState.canShowModInspector)
    }

    func testSmartModSetFiltersContentPatcherPacksAndRegularMods() throws {
        let install = try makeInstall()
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let contentPackURL = install.modDirectoryURL.appendingPathComponent("FarmVisuals")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contentPackURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: contentPatcherURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Farm Visuals",
            to: contentPackURL,
            uniqueID: "Example.FarmVisuals",
            contentPackForUniqueID: "Pathoschild.ContentPatcher"
        )

        let mods = try ModLibrary.scan(install: install)
        let state = makeState(install: install, mods: mods)

        let contentPackState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.contentPatcherMods)
        )
        let regularModState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.smapiMods)
        )

        XCTAssertEqual(contentPackState.filteredMods.map(\.displayName), ["Farm Visuals"])
        XCTAssertEqual(regularModState.filteredMods.map(\.displayName), ["Content Patcher"])
    }

    func testSmartModSetFiltersEnabledAndDisabledMods() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Active Mod", in: install)
        try makeInstalledMod(name: "Inactive Mod", in: install, enabled: false)

        let mods = try ModLibrary.scan(install: install)
        let state = makeState(install: install, mods: mods)

        let enabledState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.enabled)
        )
        let disabledState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.disabled)
        )

        XCTAssertEqual(enabledState.filteredMods.map(\.displayName), ["Active Mod"])
        XCTAssertEqual(disabledState.filteredMods.map(\.displayName), ["Inactive Mod"])
    }

    func testEmptyModListSaysWhyItIsEmpty() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Active Mod", in: install)
        let installed = makeState(install: install, mods: try ModLibrary.scan(install: install))
        let nothingInstalled = makeState(install: install, mods: [])
        func reason(
            _ state: ModManagerState,
            search: String = "",
            smartSet: SmartModSet? = nil
        ) -> EmptyModListReason? {
            ModManagerPresentationState(
                state: state,
                searchText: search,
                selectedModIDs: [],
                selectedLibraryItemID: smartSet.map(ModLibrarySelection.smartID)
                    ?? ModLibrarySelection.initialID
            ).emptyModListReason
        }

        XCTAssertNil(reason(installed))
        XCTAssertNil(reason(installed, search: "active"))
        XCTAssertEqual(reason(installed, search: "missing"), .noSearchResults)
        XCTAssertEqual(reason(installed, search: "active", smartSet: .disabled), .noSearchResults)
        XCTAssertEqual(reason(installed, search: "  ", smartSet: .disabled), .emptySmartModSet)
        XCTAssertEqual(reason(nothingInstalled), .noInstalledMods)
        XCTAssertEqual(reason(nothingInstalled, search: "active"), .noInstalledMods)
    }

    func testSmartModSetFiltersUpdatesAvailable() throws {
        let install = try makeInstall()
        let updatedURL = install.modDirectoryURL.appendingPathComponent("UpdateMe")
        let currentURL = install.modDirectoryURL.appendingPathComponent("AlreadyCurrent")

        try FileManager.default.createDirectory(at: updatedURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: currentURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Update Me",
            to: updatedURL,
            version: "1.0.0",
            uniqueID: "Example.UpdateMe"
        )
        try writeManifest(
            name: "Already Current",
            to: currentURL,
            version: "1.0.0",
            uniqueID: "Example.AlreadyCurrent"
        )

        let mods = try ModLibrary.scan(install: install)
        var state = makeState(install: install, mods: mods)
        state.availableUpdates = [
            ModAvailableUpdate(
                modID: "Example.UpdateMe".normalizedDependencyID,
                displayName: "Update Me",
                installedVersion: "1.0.0",
                latestVersion: "2.0.0",
                downloadURL: nil
            ),
            ModAvailableUpdate(
                modID: "Example.AlreadyCurrent".normalizedDependencyID,
                displayName: "Already Current",
                installedVersion: "1.0.0",
                latestVersion: "1.0.0",
                downloadURL: nil
            )
        ]

        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.updatesAvailable)
        )

        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Update Me"])
    }

    func testSmartModSetSplitsWarningsFromErrors() throws {
        let install = try makeInstall()
        let optionalOnlyURL = install.modDirectoryURL.appendingPathComponent("OptionalOnly")
        let requiredURL = install.modDirectoryURL.appendingPathComponent("RequiredMissing")
        let mixedURL = install.modDirectoryURL.appendingPathComponent("MixedProblems")
        let cleanURL = install.modDirectoryURL.appendingPathComponent("CleanMod")

        try FileManager.default.createDirectory(at: optionalOnlyURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: requiredURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mixedURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cleanURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Optional Only",
            to: optionalOnlyURL,
            dependencies: [(uniqueID: "Example.OptionalDependency", isRequired: false)]
        )
        try writeManifest(
            name: "Required Missing",
            to: requiredURL,
            dependencies: [(uniqueID: "Example.RequiredDependency", isRequired: true)]
        )
        try writeManifest(
            name: "Mixed Problems",
            to: mixedURL,
            dependencies: [
                (uniqueID: "Example.RequiredDependency", isRequired: true),
                (uniqueID: "Example.OptionalDependency", isRequired: false)
            ]
        )
        try writeManifest(name: "Clean Mod", to: cleanURL)

        let mods = try ModLibrary.scan(install: install)
        let state = makeState(install: install, mods: mods)
        let warningState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.warnings)
        )
        let errorState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.smartID(.errors)
        )

        XCTAssertEqual(Set(warningState.filteredMods.map(\.displayName)), ["Optional Only"])
        XCTAssertEqual(Set(errorState.filteredMods.map(\.displayName)), ["Required Missing", "Mixed Problems"])
    }

    func testLegacyProblemsSmartModSetSelectionMigratesToErrors() {
        XCTAssertEqual(
            ModLibrarySelection(id: "smart:problems"),
            .builtInSmart(.errors)
        )
    }

    func testUserSmartModSetFiltersUsingSavedSearch() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)
        try makeInstalledMod(name: "Farm Visuals", in: install)

        let mods = try ModLibrary.scan(install: install)
        let smartModSet = UserSmartModSet(
            id: "farm",
            name: "Farm Mods",
            searchText: "Farm",
            systemImageName: "leaf"
        )
        let state = makeState(
            install: install,
            mods: mods,
            userSmartModSets: [smartModSet]
        )

        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.userSmartID(smartModSet.id)
        )

        XCTAssertEqual(presentationState.librarySelection, .userSmart(smartModSet.id))
        XCTAssertEqual(presentationState.librarySelection.userSmartModSetID, smartModSet.id)
        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Farm Visuals"])
        XCTAssertEqual(presentationState.selectedLibraryItem?.title, "Farm Mods")
        XCTAssertEqual(presentationState.selectedLibraryItem?.systemImage, "leaf")
        XCTAssertEqual(presentationState.selectedLibraryItem?.count, 1)
        XCTAssertEqual(presentationState.selectedLibraryItem?.kind, .userSmartModSet)
        XCTAssertEqual(presentationState.selectedLibraryItem?.isUserEditable, true)
        XCTAssertFalse(presentationState.canShowDisplayedModStates)
        XCTAssertFalse(presentationState.canEditDisplayedModStates)
    }

    func testUserSmartModSetCombinesSavedSearchWithCurrentSearch() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "First Enabled", in: install)
        try makeInstalledMod(name: "Second Enabled", in: install)
        try makeInstalledMod(name: "Second Disabled", in: install, enabled: false)

        let mods = try ModLibrary.scan(install: install)
        let smartModSet = UserSmartModSet(
            id: "enabled",
            name: "Enabled Mods",
            searchText: "state:enabled"
        )
        let state = makeState(
            install: install,
            mods: mods,
            userSmartModSets: [smartModSet]
        )

        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "Second",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.userSmartID(smartModSet.id)
        )

        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Second Enabled"])
    }

    func testMissingUserSmartModSetSelectionFallsBackToDefaultModSet() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Some Mod", in: install)
        let mods = try ModLibrary.scan(install: install)
        let state = makeState(install: install, mods: mods)

        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.userSmartID("missing")
        )

        XCTAssertEqual(presentationState.librarySelection, .modSet(ModSetStore.defaultSetID))
        XCTAssertEqual(presentationState.selectedLibraryItem?.kind, .modSet)
    }

    func testModSetSelectionIsKeptUntilTheSetsAreRead() throws {
        let install = try makeInstall()
        let selectionID = ModLibrarySelection.modSetID("favorites")

        XCTAssertEqual(
            ModLibrarySelection.resolvedID(
                selectionID,
                in: makeState(install: install, mods: [], modSets: [])
            ),
            selectionID
        )
        XCTAssertEqual(
            ModLibrarySelection.resolvedID(selectionID, in: makeState(install: install, mods: [])),
            ModLibrarySelection.modSetID(ModSetStore.defaultSetID)
        )
    }

    func testLibraryItemsRepresentBuiltInUserSmartAndRegularModSets() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)

        let mods = try ModLibrary.scan(install: install)
        let userSet = ModSetStore.snapshotSet(
            id: "favorites",
            name: "Favorites",
            from: mods
        )
        let smartModSet = UserSmartModSet(
            id: "content-patcher",
            name: "Content Patcher Search",
            searchText: "Content",
            systemImageName: "paintpalette"
        )
        let state = makeState(
            install: install,
            mods: mods,
            modSets: [userSet],
            userSmartModSets: [smartModSet]
        )
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: []
        )

        XCTAssertTrue(presentationState.builtInSmartModSetItems.contains {
            $0.selection == .builtInSmart(.allMods)
                && $0.kind == .builtInSmartModSet
                && !$0.isUserEditable
        })
        XCTAssertEqual(
            presentationState.userSmartModSetItems,
            [
                ModLibraryItem(
                    selection: .userSmart(smartModSet.id),
                    title: smartModSet.name,
                    systemImage: smartModSet.systemImageName,
                    count: 1,
                    kind: .userSmartModSet,
                    isUserEditable: true
                )
            ]
        )
        XCTAssertEqual(presentationState.modSetItems.first?.selection, .modSet(userSet.id))
        XCTAssertEqual(presentationState.modSetItems.first?.kind, .modSet)
        XCTAssertEqual(presentationState.modSetItems.first?.isUserEditable, true)
    }

    func testUserModSetSelectionCanEditDisplayedModStates() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Some Mod", in: install)

        let mods = try ModLibrary.scan(install: install)
        let userSet = ModSetStore.snapshotSet(
            id: "favorites",
            name: "Favorites",
            from: mods
        )
        var state = makeState(install: install, mods: mods, modSets: [userSet])
        state.selectedModSetID = userSet.id
        state.appliedModSetID = userSet.id

        let mod = try XCTUnwrap(mods.first)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [mod.id],
            selectedLibraryItemID: ModLibrarySelection.modSetID(userSet.id)
        )

        XCTAssertTrue(presentationState.canShowDisplayedModStates)
        XCTAssertTrue(presentationState.canEditDisplayedModStates)
        XCTAssertTrue(presentationState.canDeleteSelectedMod)
    }

    func testAppProvidedModSetSelectionCannotEditDisplayedModStates() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Some Mod", in: install)

        let mods = try ModLibrary.scan(install: install)
        let noneSet = ModSet(
            id: ModSetStore.noneSetID,
            name: ModSetStore.noneSetName,
            disabledFolderNames: mods.map(\.enabledFolderName),
            isEditable: false
        )
        var state = makeState(install: install, mods: mods, modSets: [noneSet])
        state.selectedModSetID = noneSet.id
        state.appliedModSetID = noneSet.id

        let mod = try XCTUnwrap(mods.first)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [mod.id],
            selectedLibraryItemID: ModLibrarySelection.modSetID(noneSet.id)
        )

        XCTAssertTrue(presentationState.canShowDisplayedModStates)
        XCTAssertFalse(presentationState.canEditDisplayedModStates)
        XCTAssertFalse(presentationState.canDeleteSelectedMod)
    }

    func testSmartModSetSelectionDisablesModSetCommands() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("SomeMod")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Some Mod", to: modURL)

        let mods = try ModLibrary.scan(install: install)
        let selectedUserSet = ModSetStore.snapshotSet(
            id: "favorites",
            name: "Favorites",
            from: mods
        )
        var state = makeState(install: install, mods: mods, modSets: [selectedUserSet])
        state.selectedModSetID = selectedUserSet.id
        state.appliedModSetID = selectedUserSet.id

        let mod = try XCTUnwrap(mods.first)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [mod.id],
            selectedLibraryItemID: ModLibrarySelection.smartID(.allMods)
        )

        XCTAssertFalse(presentationState.canEditDisplayedModStates)
        XCTAssertFalse(presentationState.canShowDisplayedModStates)
        XCTAssertTrue(presentationState.canRevealSelectedMod)
        XCTAssertFalse(presentationState.canDeleteSelectedMod)
        XCTAssertTrue(presentationState.canShowModInspector)
        XCTAssertNil(presentationState.selectedSet)
        XCTAssertNil(presentationState.selectedEditableSet)
        XCTAssertNil(presentationState.selectedDeletableSet)
        XCTAssertFalse(ModManagerCommand.compareModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.duplicateModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.editModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.deleteModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.deleteSelectedMod.isEnabled(in: presentationState))
    }

    func testUserSmartModSetSelectionDisablesModSetCommands() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Some Mod", in: install)

        let mods = try ModLibrary.scan(install: install)
        let smartModSet = UserSmartModSet(
            id: "some",
            name: "Some Mods",
            searchText: "Some"
        )
        let state = makeState(
            install: install,
            mods: mods,
            userSmartModSets: [smartModSet]
        )

        let mod = try XCTUnwrap(mods.first)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [mod.id],
            selectedLibraryItemID: ModLibrarySelection.userSmartID(smartModSet.id)
        )

        XCTAssertFalse(presentationState.canEditDisplayedModStates)
        XCTAssertFalse(presentationState.canShowDisplayedModStates)
        XCTAssertTrue(presentationState.canRevealSelectedMod)
        XCTAssertFalse(presentationState.canDeleteSelectedMod)
        XCTAssertTrue(presentationState.canShowModInspector)
        XCTAssertNil(presentationState.selectedSet)
        XCTAssertNil(presentationState.selectedEditableSet)
        XCTAssertNil(presentationState.selectedDeletableSet)
        XCTAssertFalse(ModManagerCommand.compareModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.duplicateModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.editModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.deleteModSet.isEnabled(in: presentationState))
        XCTAssertFalse(ModManagerCommand.deleteSelectedMod.isEnabled(in: presentationState))
    }

    func testPruneExpiredArchivesRequiresAnArchiveOlderThanRetentionPeriod() throws {
        let install = try makeInstall()
        var state = makeState(install: install, mods: [])
        let referenceDate = Date(timeIntervalSince1970: 2_000_000_000)
        let retentionInterval = state.archiveSettings.retentionInterval

        func canPrune(_ state: ModManagerState) -> Bool {
            ModManagerPresentationState(
                state: state,
                searchText: "",
                selectedModIDs: []
            )
            .canPruneExpiredArchives(asOf: referenceDate)
        }

        XCTAssertFalse(canPrune(state))

        state.archiveSummary = ModArchiveSummary(
            archivedModCount: 1,
            oldestArchiveDate: referenceDate.addingTimeInterval(-retentionInterval + 1)
        )
        XCTAssertFalse(canPrune(state))

        state.archiveSummary.oldestArchiveDate = referenceDate.addingTimeInterval(
            -retentionInterval
        )
        XCTAssertFalse(canPrune(state))

        state.archiveSummary.oldestArchiveDate = referenceDate.addingTimeInterval(
            -retentionInterval - 1
        )
        XCTAssertTrue(canPrune(state))
    }

    func testSelectedSetInheritanceContextClassifiesInheritedAndOverriddenMods() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha")
        try makeInstalledMod(name: "Beta", in: install, folderName: "Beta")
        let mods = try ModLibrary.scan(install: install)
        let base = ModSet(id: "base", name: "Base", disabledFolderNames: ["Alpha"])
        let child = ModSet(
            id: "child",
            name: "Child",
            disabledFolderNames: ["Beta"],
            parentID: "base"
        )
        var state = makeState(install: install, mods: mods, modSets: [base, child])
        state.selectedModSetID = "child"
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.modSetID("child")
        )

        let context = try XCTUnwrap(presentationState.selectedSetInheritanceContext)
        XCTAssertEqual(context.baseSetName, "Base")

        let alpha = try XCTUnwrap(mods.first { $0.enabledFolderName == "Alpha" })
        let beta = try XCTUnwrap(mods.first { $0.enabledFolderName == "Beta" })
        XCTAssertEqual(context.state(for: alpha), .inherited)
        XCTAssertEqual(context.state(for: beta), .overridden)
        // Alpha is disabled by the base, Beta is not.
        XCTAssertFalse(context.baseEnabled(for: alpha))
        XCTAssertTrue(context.baseEnabled(for: beta))
        // Only an override can be reverted, whether or not the mod is selected.
        XCTAssertFalse(presentationState.canRevertToBase(alpha))
        XCTAssertTrue(presentationState.canRevertToBase(beta))
    }

    func testStandaloneSetHasNoInheritanceContext() throws {
        let install = try makeInstall()
        let mods = try ModLibrary.scan(install: install)
        let standalone = ModSet(id: "solo", name: "Solo", disabledFolderNames: [])
        var state = makeState(install: install, mods: mods, modSets: [standalone])
        state.selectedModSetID = "solo"
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.modSetID("solo")
        )

        XCTAssertNil(presentationState.selectedSetInheritanceContext)
    }

    func testModSetItemsCarryInheritanceIndicator() throws {
        let install = try makeInstall()
        let mods = try ModLibrary.scan(install: install)
        let sets = [
            ModSet(id: "base", name: "Base", disabledFolderNames: []),
            ModSet(id: "child", name: "Child", disabledFolderNames: [], parentID: "base"),
            ModSet(id: "orphan", name: "Orphan", disabledFolderNames: [], parentID: "deleted")
        ]
        let state = makeState(install: install, mods: mods, modSets: sets)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.modSetID("base")
        )

        let itemsByID = Dictionary(
            uniqueKeysWithValues: presentationState.modSetItems.map { ($0.selection.id, $0) }
        )
        XCTAssertNil(itemsByID[ModLibrarySelection.modSetID("base")]?.inheritsFromName)
        XCTAssertEqual(itemsByID[ModLibrarySelection.modSetID("child")]?.inheritsFromName, "Base")
        // A dangling base id shows no indicator rather than a broken one.
        XCTAssertNil(itemsByID[ModLibrarySelection.modSetID("orphan")]?.inheritsFromName)
    }

    func testAvailableBaseSetsForNewSetIncludesAllSetsSorted() throws {
        let install = try makeInstall()
        let mods = try ModLibrary.scan(install: install)
        let sets = [
            ModSet(id: "b", name: "Bravo", disabledFolderNames: []),
            ModSet(id: "a", name: "Alpha", disabledFolderNames: [])
        ]
        let state = makeState(install: install, mods: mods, modSets: sets)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.modSetID("a")
        )

        // Creating a brand-new set: every existing set is an eligible base,
        // sorted by name.
        let eligible = presentationState.availableBaseSets(forEditing: nil)
        XCTAssertEqual(eligible.map(\.name), ["Alpha", "Bravo"])
    }

    func testRecentListsShowModsFromTheLast30Days() throws {
        let install = try makeInstall()
        for name in ["Added", "Added Too Long Ago", "Updated", "Updated Too Long Ago"] {
            try makeInstalledMod(name: name, in: install)
        }
        let mods = try ModLibrary.scan(install: install)
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let limit = now.addingTimeInterval(-30 * 24 * 60 * 60)
        let beforeLimit = limit.addingTimeInterval(-1)
        var state = makeState(install: install, mods: mods)
        state.auditTrail.entries = [
            makeAuditEntry(.modsAdded, "Added Too Long Ago", at: beforeLimit, in: mods),
            makeAuditEntry(.modsUpdated, "Updated Too Long Ago", at: beforeLimit, in: mods),
            makeAuditEntry(.modsAdded, "Added", at: limit, in: mods),
            makeAuditEntry(.modsUpdated, "Updated", at: limit, in: mods)
        ]
        // More newer entries than Activity shows.
        state.auditTrail.entries += (0..<AuditLogStore.recentEntryLimit).map { _ in
            makeAuditEntry(.modEnabled, "Added", at: now, in: mods)
        }

        XCTAssertEqual(modNames(in: .recentlyAdded, state: state, now: now), ["Added"])
        XCTAssertEqual(modNames(in: .recentlyUpdated, state: state, now: now), ["Updated"])
    }

    func testRecentlyUpdatedUsesTheDateOfTheReplacedCopy() throws {
        let install = try makeInstall()
        for name in ["Updated", "Updated Too Long Ago"] {
            try makeInstalledMod(name: name, in: install)
        }
        let mods = try ModLibrary.scan(install: install)
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let limit = now.addingTimeInterval(-30 * 24 * 60 * 60)
        var state = makeState(install: install, mods: mods)
        state.archivedMods = [
            try makeArchivedMod("Updated", reason: .updated, date: limit, in: mods),
            try makeArchivedMod(
                "Updated Too Long Ago",
                reason: .updated,
                date: limit.addingTimeInterval(-1),
                in: mods
            )
        ]

        XCTAssertEqual(modNames(in: .recentlyUpdated, state: state, now: now), ["Updated"])
    }

    func testRecentlyDeletedShowsEveryDeletedModThatCanBeRestored() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Example", in: install)
        let mods = try ModLibrary.scan(install: install)
        var state = makeState(install: install, mods: [])
        state.archivedMods = [
            try makeArchivedMod("Example", reason: .deleted, date: .distantPast, in: mods)
        ]

        XCTAssertEqual(
            ModFilterEngine.recentlyDeletedArchivedMods(in: state).map(\.displayName),
            ["Example"]
        )
    }

    func testAvailableBaseSetsExcludesSelfAndCycleCreatingChoices() throws {
        let install = try makeInstall()
        let mods = try ModLibrary.scan(install: install)
        let sets = [
            ModSet(id: "root", name: "Root", disabledFolderNames: []),
            ModSet(id: "child", name: "Child", disabledFolderNames: [], parentID: "root"),
            ModSet(id: "other", name: "Other", disabledFolderNames: [])
        ]
        let state = makeState(install: install, mods: mods, modSets: sets)
        let presentationState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            selectedLibraryItemID: ModLibrarySelection.modSetID("root")
        )

        // Editing "root": it cannot inherit from itself or from its descendant
        // "child" (that would form a cycle), but "other" is fine.
        let eligible = presentationState.availableBaseSets(forEditing: "root")
        XCTAssertEqual(eligible.map(\.id), ["other"])
    }

    private func modNames(
        in smartSet: SmartModSet,
        state: ModManagerState,
        now: Date
    ) -> [String] {
        let context = ModFilterContext(
            state: state,
            dependencyGraph: ModDependencyGraph(mods: state.mods),
            now: now
        )
        return state.mods
            .filter { ModFilterEngine.includes($0, in: smartSet, context: context) }
            .map(\.displayName)
    }

    private func makeAuditEntry(
        _ action: AuditLogAction,
        _ modName: String,
        at date: Date,
        in mods: [ModInfo]
    ) -> AuditLogEntry {
        AuditLogEntry(
            timestamp: date,
            action: action,
            summary: "",
            modsDirectoryPath: "",
            selectedModSetID: ModSetStore.defaultSetID,
            selectedModSetName: nil,
            appliedModSetID: nil,
            subjects: mods
                .filter { $0.displayName == modName }
                .map { ModManagerAuditSubjects.mod($0) }
        )
    }

    private func makeArchivedMod(
        _ modName: String,
        reason: ModArchiveReason,
        date: Date,
        in mods: [ModInfo]
    ) throws -> ArchivedModInfo {
        let mod = try XCTUnwrap(mods.first { $0.displayName == modName })
        let containerURL = temporaryDirectory.appendingPathComponent(modName, isDirectory: true)
        return ArchivedModInfo(
            url: containerURL.appendingPathComponent(mod.folderName, isDirectory: true),
            containerURL: containerURL,
            folderName: mod.folderName,
            reason: reason,
            archivedDate: date,
            manifest: mod.manifest
        )
    }

    private func makeState(
        install: StardewInstall,
        mods: [ModInfo],
        modSets: [ModSet]? = nil,
        userSmartModSets: [UserSmartModSet] = []
    ) -> ModManagerState {
        let sets = modSets ?? [
            ModSet(
                id: ModSetStore.defaultSetID,
                name: ModSetStore.defaultSetName,
                disabledFolderNames: [],
                isEditable: false
            )
        ]

        return ModManagerState(
            modsDirectoryPath: install.modDirectoryURL.path,
            status: install.status(),
            hasSavedFolderAccess: true,
            mods: mods,
            invalidModFolders: [],
            archivedMods: [],
            archiveSummary: ModArchiveSummary(),
            archiveSettings: ArchiveSettings(
                automaticallyPrunesExpiredArchives: false,
                retentionDays: ArchiveSettings.defaultRetentionDays
            ),
            hasLoadedMods: true,
            modSets: sets,
            userSmartModSets: userSmartModSets,
            selectedModSetID: ModSetStore.defaultSetID,
            appliedModSetID: ModSetStore.defaultSetID,
            activityStatus: nil,
            auditTrail: AuditTrailState(
                logPath: install.modSetDirectory.appendingPathComponent("Audit Log.json").path,
                entries: [],
                lastErrorMessage: nil
            ),
            pendingSourceCleanupOffer: nil
        )
    }
}
