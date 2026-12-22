import XCTest
@testable import SeedBox

final class SeedBoxRouteTests: XCTestCase {
    private let visibleMod = ModInfo(
        id: "visible-mod",
        folderName: "VisibleMod",
        url: URL(fileURLWithPath: "/tmp/SeedBoxTests/Mods/VisibleMod"),
        isEnabled: true,
        manifest: nil
    )
    private let hiddenFromWarningsMod = ModInfo(
        id: "hidden-mod",
        folderName: "HiddenMod",
        url: URL(fileURLWithPath: "/tmp/SeedBoxTests/Mods/HiddenMod"),
        isEnabled: true,
        manifest: nil
    )

    func testDispatchesSheetRoutes() {
        for (route, expectedSheet) in [
            (SeedBoxRoute.problems, ModManagerSheet.problems),
            (.activity, .activity),
            (.restoreHistory, .restoreHistory)
        ] {
            var presentation = ModManagerViewPresentation()
            var selectedLibraryItemID = ModLibrarySelection.initialID
            var searchText = ""
            var selectedModIDs: Set<String> = ["selected-mod"]

            let result = makeDispatcher().dispatch(
                route,
                presentation: &presentation,
                selectedLibraryItemID: &selectedLibraryItemID,
                searchText: &searchText,
                selectedModIDs: &selectedModIDs
            )

            XCTAssertEqual(result, .handled)
            XCTAssertEqual(presentation.sheet?.id, expectedSheet.id)
            XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
            XCTAssertEqual(selectedModIDs, ["selected-mod"])
        }
    }

    func testDiagnosticsRouteOpensSettingsAndLeavesTheWindowAlone() {
        var presentation = ModManagerViewPresentation()
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .diagnostics,
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .opensSettings(.diagnostics))
        XCTAssertNil(presentation.sheet)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
        XCTAssertEqual(selectedModIDs, ["selected-mod"])
    }

    func testDispatchesLibraryRoute() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = "missing-mod-set-id"
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .library,
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
        XCTAssertTrue(selectedModIDs.isEmpty)
    }

    func testDispatchesProblemFilterRoutesToSmartModSets() {
        assertSmartRoute(.warnings, selects: .warnings)
        assertSmartRoute(.errors, selects: .errors)
    }

    func testDispatchesSmartModSetRoute() {
        assertSmartRoute(.smartModSet(.updatesAvailable), selects: .updatesAvailable)
    }

    func testDispatchesUserSmartModSetRoute() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .userSmartModSet(id: "visible"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.userSmartID("visible"))
        XCTAssertTrue(selectedModIDs.isEmpty)
    }

    func testMissingUserSmartModSetRouteIsUnavailable() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .userSmartModSet(id: "missing"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.activity.id)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
        XCTAssertEqual(selectedModIDs, ["selected-mod"])
    }

    func testModSetRouteOpensTheSetInUse() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.smartID(.allMods)
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher(modSetInUse: "favorites").dispatch(
            .modSet(id: "favorites"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        XCTAssertNil(presentation.alert)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.modSetID("favorites"))
        XCTAssertTrue(selectedModIDs.isEmpty)
    }

    func testModSetRouteAsksBeforeSwitchingToAnotherSet() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .modSet(id: "favorites"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        guard case .switchModSet(let set) = presentation.alert else {
            return XCTFail("Expected a question before switching")
        }
        XCTAssertEqual(set.id, "favorites")
        // The window still shows the set in use.
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
        XCTAssertEqual(selectedModIDs, ["selected-mod"])
    }

    func testModSetRouteAsksBeforeApplyingASelectedSetThatIsNotApplied() {
        var state = makeState(modSetInUse: "favorites")
        state.appliedModSetID = nil
        var presentation = ModManagerViewPresentation()
        var selectedLibraryItemID = ModLibrarySelection.modSetID("favorites")
        var searchText = ""
        var selectedModIDs: Set<String> = []

        SeedBoxRouteDispatcher(state: state).dispatch(
            .modSet(id: "favorites"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(presentation.alert?.id, "switch-mod-set-favorites")
    }

    func testModSetRouteWarnsAboutMissingRequirementsInTheSameQuestion() {
        var state = makeState()
        state.mods.append(
            ModInfo(
                id: "needy-mod",
                folderName: "NeedyMod",
                url: URL(fileURLWithPath: "/tmp/SeedBoxTests/Mods/NeedyMod"),
                isEnabled: true,
                manifest: ModManifest(
                    name: "Needy Mod",
                    uniqueID: "Tests.NeedyMod",
                    dependencies: [
                        ModManifest.Dependency(uniqueID: "Tests.MissingMod", isRequired: true)
                    ]
                )
            )
        )
        var presentation = ModManagerViewPresentation()
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = []

        SeedBoxRouteDispatcher(state: state).dispatch(
            .modSet(id: "favorites"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        guard case .dependency(let confirmation) = presentation.alert,
              case .selectModSet(let setID) = confirmation.action
        else {
            return XCTFail("Expected the missing-requirements question")
        }
        XCTAssertEqual(setID, "favorites")
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
    }

    func testModSetRouteDoesNotSwitchDuringAProblemSearch() throws {
        var state = makeState()
        state.bisectionSession = try XCTUnwrap(
            ModBisection.start(enabledTokens: ["hiddenmod", "visiblemod"], disabledTokens: [])
        )
        var presentation = ModManagerViewPresentation(sheet: .bisection)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = []

        let result = SeedBoxRouteDispatcher(state: state).dispatch(
            .modSet(id: "favorites"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .unavailable)
        XCTAssertNil(presentation.alert)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.bisection.id)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
    }

    func testMissingModSetRouteIsUnavailable() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            .modSet(id: "missing"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.activity.id)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.initialID)
        XCTAssertEqual(selectedModIDs, ["selected-mod"])
    }

    func testDispatchesModRouteWithoutChangingCompatibleLibrarySelection() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.smartID(.allMods)
        var searchText = ""
        var selectedModIDs: Set<String> = []

        let result = makeDispatcher().dispatch(
            .mod(id: visibleMod.id),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.smartID(.allMods))
        XCTAssertEqual(selectedModIDs, [visibleMod.id])
    }

    func testDispatchesModRouteByFallingBackToAllModsWhenCurrentFilterExcludesIt() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.smartID(.warnings)
        var searchText = ""
        var selectedModIDs: Set<String> = []

        let result = makeDispatcher().dispatch(
            .mod(id: hiddenFromWarningsMod.id),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled)
        XCTAssertNil(presentation.sheet)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.smartID(.allMods))
        XCTAssertEqual(selectedModIDs, [hiddenFromWarningsMod.id])
    }

    func testModRouteClearsOnlyASearchThatHidesTheMod() {
        for (search, expected) in [("visible", ""), ("hidden", "hidden")] {
            var presentation = ModManagerViewPresentation()
            var selectedLibraryItemID = ModLibrarySelection.smartID(.allMods)
            var searchText = search
            var selectedModIDs: Set<String> = []

            makeDispatcher().dispatch(
                .mod(id: hiddenFromWarningsMod.id),
                presentation: &presentation,
                selectedLibraryItemID: &selectedLibraryItemID,
                searchText: &searchText,
                selectedModIDs: &selectedModIDs
            )

            XCTAssertEqual(searchText, expected)
            XCTAssertEqual(selectedModIDs, [hiddenFromWarningsMod.id])
        }
    }

    func testMissingModRouteIsUnavailable() {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.smartID(.allMods)
        var searchText = ""
        var selectedModIDs: Set<String> = []

        let result = makeDispatcher().dispatch(
            .mod(id: "missing-mod"),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.activity.id)
        XCTAssertEqual(selectedLibraryItemID, ModLibrarySelection.smartID(.allMods))
        XCTAssertTrue(selectedModIDs.isEmpty)
    }

    private func assertSmartRoute(
        _ route: SeedBoxRoute,
        selects smartSet: SmartModSet,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var presentation = ModManagerViewPresentation(sheet: .activity)
        var selectedLibraryItemID = ModLibrarySelection.initialID
        var searchText = ""
        var selectedModIDs: Set<String> = ["selected-mod"]

        let result = makeDispatcher().dispatch(
            route,
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )

        XCTAssertEqual(result, .handled, file: file, line: line)
        XCTAssertNil(presentation.sheet, file: file, line: line)
        XCTAssertEqual(
            selectedLibraryItemID,
            ModLibrarySelection.smartID(smartSet),
            file: file,
            line: line
        )
        XCTAssertTrue(selectedModIDs.isEmpty, file: file, line: line)
    }

    private func makeDispatcher(
        modSetInUse: String = ModSetStore.defaultSetID
    ) -> SeedBoxRouteDispatcher {
        SeedBoxRouteDispatcher(state: makeState(modSetInUse: modSetInUse))
    }

    private func makeState(modSetInUse: String = ModSetStore.defaultSetID) -> ModManagerState {
        let defaultSet = ModSet(
            id: ModSetStore.defaultSetID,
            name: ModSetStore.defaultSetName,
            disabledFolderNames: [],
            isEditable: false
        )
        let favoritesSet = ModSet(
            id: "favorites",
            name: "Favorites",
            disabledFolderNames: []
        )
        return ModManagerState(
            modsDirectoryPath: "/tmp/SeedBoxTests/Stardew Valley/Contents/MacOS/Mods",
            status: InstallationStatus(
                modDirectoryExists: true,
                issues: []
            ),
            hasSavedFolderAccess: true,
            mods: [visibleMod, hiddenFromWarningsMod],
            invalidModFolders: [],
            archivedMods: [],
            archiveSummary: ModArchiveSummary(),
            archiveSettings: ArchiveSettings(
                automaticallyPrunesExpiredArchives: false,
                retentionDays: ArchiveSettings.defaultRetentionDays
            ),
            hasLoadedMods: true,
            modSets: [defaultSet, favoritesSet],
            userSmartModSets: [
                UserSmartModSet(
                    id: "visible",
                    name: "Visible Mods",
                    searchText: "Visible"
                )
            ],
            selectedModSetID: modSetInUse,
            appliedModSetID: modSetInUse,
            activityStatus: nil,
            auditTrail: AuditTrailState(
                logPath: "/tmp/SeedBoxTests/Audit Log.json",
                entries: [],
                lastErrorMessage: nil
            ),
            pendingSourceCleanupOffer: nil
        )
    }
}
