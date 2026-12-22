import XCTest
@testable import SeedBox

final class ModManagerPresentationStateTests: SeedBoxTestCase {
    func testFiltersAndSelectsModsUsingDependencyGraph() throws {
        let install = try makeInstall()
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent(".ContentPatcher")
        let expandedURL = install.modDirectoryURL.appendingPathComponent("StardewValleyExpanded")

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
            libraryFilter: .builtInSmart(.contentPatcherMods)
        )
        let regularModState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            libraryFilter: .builtInSmart(.smapiMods)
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
            libraryFilter: .builtInSmart(.enabled)
        )
        let disabledState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            libraryFilter: .builtInSmart(.disabled)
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
                libraryFilter: smartSet.map(ModLibraryFilter.builtInSmart)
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
            libraryFilter: .builtInSmart(.updatesAvailable)
        )

        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Update Me"])
    }

    func testSmartModSetSplitsWarningsFromErrors() throws {
        let install = try makeInstall()
        let optionalOnlyURL = install.modDirectoryURL.appendingPathComponent("OptionalOnly")
        let requiredURL = install.modDirectoryURL.appendingPathComponent("RequiredMissing")
        let mixedURL = install.modDirectoryURL.appendingPathComponent("MixedProblems")
        let cleanURL = install.modDirectoryURL.appendingPathComponent("CleanMod")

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
            libraryFilter: .builtInSmart(.warnings)
        )
        let errorState = ModManagerPresentationState(
            state: state,
            searchText: "",
            selectedModIDs: [],
            libraryFilter: .builtInSmart(.errors)
        )

        XCTAssertEqual(Set(warningState.filteredMods.map(\.displayName)), ["Optional Only"])
        XCTAssertEqual(Set(errorState.filteredMods.map(\.displayName)), ["Required Missing", "Mixed Problems"])
    }

    func testWindowReopensOnTheSameFilter() {
        for filter in SmartModSet.allCases.map(ModLibraryFilter.builtInSmart) + [.userSmart("saved")] {
            XCTAssertEqual(ModLibraryFilter(rawValue: filter.rawValue), filter)
        }
        XCTAssertNil(ModLibraryFilter(rawValue: "smart:unknown"))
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
            libraryFilter: .userSmart(smartModSet.id)
        )

        XCTAssertEqual(presentationState.librarySelection, .filter(.userSmart(smartModSet.id)))
        XCTAssertEqual(presentationState.filteredMods.map(\.displayName), ["Farm Visuals"])
        let item = try XCTUnwrap(presentationState.userSmartModSetItems.first)
        XCTAssertEqual(item.title, "Farm Mods")
        XCTAssertEqual(item.systemImage, "leaf")
        XCTAssertEqual(item.count, 1)
        XCTAssertEqual(item.kind, .userSmartModSet)
        XCTAssertTrue(item.isUserEditable)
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
            libraryFilter: .userSmart(smartModSet.id)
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
            libraryFilter: .userSmart("missing")
        )

        XCTAssertEqual(presentationState.librarySelection, .modSet(ModSetStore.defaultSetID))
    }

    func testWindowShowsTheSelectedSetBeforeTheSetsAreRead() throws {
        var state = makeState(install: try makeInstall(), modSets: [])
        state.selectedModSetID = "favorites"

        XCTAssertEqual(ModLibrarySelection(filter: nil, in: state), .modSet("favorites"))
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
            $0.selection == .filter(.builtInSmart(.allMods))
                && $0.kind == .builtInSmartModSet
                && !$0.isUserEditable
        })
        XCTAssertEqual(
            presentationState.userSmartModSetItems,
            [
                ModLibraryItem(
                    selection: .filter(.userSmart(smartModSet.id)),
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
            selectedModIDs: [mod.id]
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
            selectedModIDs: [mod.id]
        )

        XCTAssertTrue(presentationState.canShowDisplayedModStates)
        XCTAssertFalse(presentationState.canEditDisplayedModStates)
        XCTAssertFalse(presentationState.canDeleteSelectedMod)
    }

    func testCommandsAreOffWhileTheSidebarHighlightsAnotherSet() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Some Mod", in: install)
        let mods = try ModLibrary.scan(install: install)
        let baseSet = ModSetStore.snapshotSet(id: "base", name: "Base", from: mods)
        var usedSet = ModSetStore.snapshotSet(id: "used", name: "Used", from: mods)
        usedSet.parentID = baseSet.id
        var state = makeState(install: install, mods: mods, modSets: [baseSet, usedSet])
        state.selectedModSetID = usedSet.id
        state.appliedModSetID = usedSet.id

        func presentationState(highlighting id: ModSet.ID?) -> ModManagerPresentationState {
            ModManagerPresentationState(
                state: state,
                searchText: "",
                selectedModIDs: [],
                highlightedModSetID: id
            )
        }

        let highlighting = presentationState(highlighting: baseSet.id)
        XCTAssertEqual(highlighting.sidebarSelection, .modSet(baseSet.id))
        XCTAssertEqual(highlighting.librarySelection, .modSet(usedSet.id))
        XCTAssertNil(highlighting.selectedSet)
        XCTAssertFalse(highlighting.canEditDisplayedModStates)
        XCTAssertFalse(ModManagerCommand.deleteModSet.isEnabled(in: highlighting))
        XCTAssertFalse(ModManagerCommand.exportModSet.isEnabled(in: highlighting))
        XCTAssertNotNil(highlighting.selectedSetInheritanceContext)

        for id in [nil, "a set that is gone", usedSet.id] {
            let other = presentationState(highlighting: id)
            XCTAssertEqual(other.sidebarSelection, .modSet(usedSet.id))
            XCTAssertEqual(other.selectedSet?.id, usedSet.id)
            XCTAssertTrue(ModManagerCommand.deleteModSet.isEnabled(in: other))
        }
    }

    func testEnableAndDisableNeedASelectedModTheyWouldChange() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "On", in: install)
        try makeInstalledMod(name: "Off", in: install, enabled: false)
        let mods = try ModLibrary.scan(install: install)
        let userSet = ModSetStore.snapshotSet(id: "favorites", name: "Favorites", from: mods)
        var state = makeState(install: install, mods: mods, modSets: [userSet])
        state.selectedModSetID = userSet.id
        state.appliedModSetID = userSet.id

        func enabledCommands(selecting names: Set<String>, searchText: String = "") -> [Bool] {
            let presentationState = ModManagerPresentationState(
                state: state,
                searchText: searchText,
                selectedModIDs: Set(mods.filter { names.contains($0.displayName) }.map(\.id))
            )
            return [ModManagerCommand.enableSelectedMods, .disableSelectedMods].map {
                $0.isEnabled(in: presentationState)
            }
        }

        XCTAssertEqual(enabledCommands(selecting: []), [false, false])
        XCTAssertEqual(enabledCommands(selecting: ["On"]), [false, true])
        XCTAssertEqual(enabledCommands(selecting: ["Off"]), [true, false])
        XCTAssertEqual(enabledCommands(selecting: ["On", "Off"]), [true, true])
        // A mod that the search hides stays as it is.
        XCTAssertEqual(enabledCommands(selecting: ["On", "Off"], searchText: "Off"), [true, false])
    }

    func testAddModsIsOffWhileModsAreBeingAdded() throws {
        let install = try makeInstall()
        let state = makeState(install: install, mods: [], modSets: [])

        for isBusy in [false, true] {
            let presentationState = ModManagerPresentationState(
                state: state,
                searchText: "",
                selectedModIDs: [],
                isBusyAddingMods: isBusy
            )
            XCTAssertEqual(ModManagerCommand.addMods.isEnabled(in: presentationState), !isBusy)
            XCTAssertTrue(ModManagerCommand.createModSet.isEnabled(in: presentationState))
        }
    }

    func testSmartModSetSelectionDisablesModSetCommands() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("SomeMod")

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
            libraryFilter: .builtInSmart(.allMods)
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
            libraryFilter: .userSmart(smartModSet.id)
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
            selectedModIDs: []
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
            selectedModIDs: []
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
            selectedModIDs: []
        )

        let itemsByID = Dictionary(
            uniqueKeysWithValues: presentationState.modSetItems.map { ($0.selection, $0) }
        )
        XCTAssertNil(itemsByID[.modSet("base")]?.inheritsFromName)
        XCTAssertEqual(itemsByID[.modSet("child")]?.inheritsFromName, "Base")
        // A dangling base id shows no indicator rather than a broken one.
        XCTAssertNil(itemsByID[.modSet("orphan")]?.inheritsFromName)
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
            selectedModIDs: []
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
            selectedModIDs: []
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
}
