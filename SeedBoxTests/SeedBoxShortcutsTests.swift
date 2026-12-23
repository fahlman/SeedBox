import XCTest
@testable import SeedBox

@MainActor
final class SeedBoxShortcutsTests: SeedBoxTestCase {
    func testShortcutRequestsMapToRoutes() {
        XCTAssertEqual(SeedBoxShortcutRequest.showProblems.route, .problems)
        XCTAssertEqual(SeedBoxShortcutRequest.showWarnings.route, .warnings)
        XCTAssertEqual(SeedBoxShortcutRequest.showErrors.route, .errors)
        XCTAssertEqual(SeedBoxShortcutRequest.showActivity.route, .activity)
        XCTAssertEqual(SeedBoxShortcutRequest.showRestoreHistory.route, .restoreHistory)
        XCTAssertEqual(SeedBoxShortcutRequest.showDiagnostics.route, .diagnostics)
    }

    func testRouterStoresAndConsumesPendingRoute() {
        let router = SeedBoxShortcutRouter(notificationCenter: NotificationCenter())

        router.request(route: .modSet(id: "favorites"))

        XCTAssertEqual(router.consumePendingRoute(), .modSet(id: "favorites"))
        XCTAssertNil(router.consumePendingRoute())
    }

    func testModSetEntityMapsFromModSet() {
        let modSet = ModSet(id: "favorites", name: "Favorites", disabledFolderNames: [])
        let entity = ModSetEntity(summary: ModSetSummary(modSet: modSet))

        XCTAssertEqual(entity.id, "favorites")
        XCTAssertEqual(entity.name, "Favorites")
    }

    func testSmartModSetEntitiesCoverBuiltInAndSavedSetsAndMapToTheirRoutes() throws {
        let viewModel = try makeUnloadedViewModel(
            saving: [UserSmartModSet(id: "recent", name: "Recent", searchText: "version:2")]
        )

        let entities = SmartModSetEntity.all(in: viewModel.state)

        XCTAssertEqual(
            entities.map { SeedBoxEntityCatalog.route(forSystemIdentifier: $0.id) },
            SmartModSet.allCases.map { .smartModSet($0) } + [.userSmartModSet(id: "recent")]
        )
        XCTAssertEqual(entities.last?.name, "Recent")
    }

    func testSmartModSetEntityRejectsOtherKinds() throws {
        let viewModel = try makeUnloadedViewModel()
        let otherEntities = SeedBoxEntityCatalog.entities(from: viewModel.state)
            .filter { $0.kind == .destination }

        XCTAssertFalse(otherEntities.isEmpty)
        XCTAssertTrue(otherEntities.compactMap(SmartModSetEntity.init(entity:)).isEmpty)
    }

    /// Shortcuts can start Seed Box, list the Mod Sets, and leave before a window
    /// opens. The next launch still has to know which set was in use.
    func testListingModSetsBeforeTheWindowLoadsSavesNothing() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.createModSet(named: "Winter")
        await viewModel.selectModSet(id: ModSetStore.noneSetID)
        let savedSets = viewModel.state.modSets.map(ModSetSummary.init(modSet:))

        let addedModURL = try makeInstalledMod(name: "Bravo", in: install)
        let askedByShortcuts = makeViewModel(
            for: install,
            defaults: defaults,
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        let listedSets = await askedByShortcuts.modSetSummaries()
        XCTAssertEqual(listedSets, savedSets)
        XCTAssertFalse(askedByShortcuts.state.hasLoadedMods)
        XCTAssertTrue(FileManager.default.fileExists(atPath: addedModURL.path))
        XCTAssertEqual(
            ModManagerPreferences(defaults: defaults).lastAppliedModSetID,
            ModSetStore.noneSetID
        )

        let reopened = makeViewModel(
            for: install,
            defaults: defaults,
            selectedModSetID: ModSetStore.noneSetID,
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        await reopened.refresh()
        XCTAssertTrue(reopened.state.isUsingModSet(id: ModSetStore.noneSetID))
        XCTAssertFalse(try mod(named: "Bravo", in: reopened).isEnabled)
    }

    /// A scan of the mods undoes an interrupted move and says so once. That has to
    /// wait for the window, which can show it.
    func testListingModSetsLeavesAnInterruptedMoveForTheWindow() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        _ = await makeReadyViewModel(for: install, defaults: defaults)
        let context = install.fileMoveTransactionContext()
        try FileManager.default.createDirectory(
            at: context.journalDirectoryURL,
            withIntermediateDirectories: true
        )
        let journal = Data("an interrupted move".utf8)
        try journal.write(to: context.journalURL)

        let askedByShortcuts = makeViewModel(for: install, defaults: defaults)
        let listedSets = await askedByShortcuts.modSetSummaries()

        XCTAssertEqual(listedSets.count, 3)
        XCTAssertEqual(try Data(contentsOf: context.journalURL), journal)
    }

    /// The window remembers the set it shows, and after a relaunch that set gets
    /// every change to a mod. A set that was only opened must not become that one.
    func testOpeningASetThatIsNotInUseNeverChangesItsChoices() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let (viewModel, winter, summer) = try await makeWinterAndSummer(in: install, defaults: defaults)

        var presentation = ModManagerViewPresentation()
        var selectedLibraryItemID = ModLibrarySelection.modSetID(summer.id)
        var selectedModIDs: Set<String> = []
        SeedBoxRouteDispatcher(state: viewModel.state).dispatch(
            .modSet(id: winter.id),
            presentation: &presentation,
            selectedLibraryItemID: &selectedLibraryItemID,
            selectedModIDs: &selectedModIDs
        )
        XCTAssertEqual(presentation.alert?.id, "switch-mod-set-\(winter.id)")

        let reopened = makeViewModel(for: install, defaults: defaults)
        let rememberedSetID = try XCTUnwrap(
            ModLibrarySelection(id: selectedLibraryItemID).selectedModSetID
        )
        await reopened.restoreSelectedModSet(id: rememberedSetID)
        await reopened.refresh()
        await reopened.setMod(try mod(named: "Alpha", in: reopened), enabled: false)

        XCTAssertEqual(reopened.state.selectedModSetID, summer.id)
        XCTAssertEqual(reopened.state.modSets.first { $0.id == winter.id }, winter)
    }

    func testTheWindowShowsAnotherSetOnlyOnceItIsApplied() async throws {
        let install = try makeInstall()
        let (viewModel, winter, summer) = try await makeWinterAndSummer(
            in: install,
            defaults: makeIsolatedUserDefaults()
        )

        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        // Bravo's folder can't be renamed.
        try setPermissions(0o555)
        let didSwitch = await viewModel.selectModSet(id: winter.id)
        try setPermissions(0o755)
        XCTAssertFalse(didSwitch)
        XCTAssertEqual(viewModel.state.selectedModSetID, summer.id)
        XCTAssertNil(ModLibrarySelection.itemID(afterSwitchingTo: winter.id, in: viewModel.state))

        await viewModel.selectModSet(id: winter.id)
        XCTAssertEqual(
            ModLibrarySelection.itemID(afterSwitchingTo: winter.id, in: viewModel.state),
            ModLibrarySelection.modSetID(winter.id)
        )
    }

    func testTheLastSessionNoticeWaitsForAnOpenAlertAndShowsOnce() {
        let notice = LastSessionNotice(
            sessionDate: Date(timeIntervalSince1970: 0),
            skippedModCount: 1,
            erroringModCount: 0
        )
        let winter = ModSet(id: "winter", name: "Winter", disabledFolderNames: [])
        var presentation = ModManagerViewPresentation(alert: .switchModSet(winter))

        presentation.showLastSessionNotice(notice)
        XCTAssertEqual(presentation.alert?.id, "switch-mod-set-winter")

        presentation.dismissAlert()
        presentation.showLastSessionNotice(notice)
        XCTAssertEqual(presentation.alert?.id, ModManagerAlert.lastSessionNotice(notice).id)

        presentation.dismissAlert()
        presentation.showLastSessionNotice(notice)
        XCTAssertNil(presentation.alert)
    }

    func testRouterKeepsOnlyTheNewestRequest() {
        let router = SeedBoxShortcutRouter(notificationCenter: NotificationCenter())

        router.request(route: .smartModSet(.warnings))
        router.request(.showProblems)

        XCTAssertEqual(router.consumePendingRoute(), .problems)
        XCTAssertNil(router.consumePendingRoute())
    }

    /// Winter has Bravo off. Summer, the set in use, has Alpha and Bravo on.
    private func makeWinterAndSummer(
        in install: StardewInstall,
        defaults: UserDefaults
    ) async throws -> (viewModel: ModManagerViewModel, winter: ModSet, summer: ModSet) {
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Winter")
        await viewModel.setMod(try mod(named: "Bravo", in: viewModel), enabled: false)
        await viewModel.createModSet(named: "Summer")
        await viewModel.setMod(try mod(named: "Bravo", in: viewModel), enabled: true)

        let winter = try XCTUnwrap(viewModel.state.modSets.first { $0.name == "Winter" })
        let summer = try XCTUnwrap(viewModel.state.modSets.first { $0.name == "Summer" })
        XCTAssertTrue(viewModel.state.isUsingModSet(id: summer.id))
        return (viewModel, winter, summer)
    }

    private func mod(named name: String, in viewModel: ModManagerViewModel) throws -> ModInfo {
        try XCTUnwrap(viewModel.state.mods.first { $0.displayName == name })
    }

    /// A view model as it is right after launch, before its first refresh.
    private func makeUnloadedViewModel(
        saving smartModSets: [UserSmartModSet] = []
    ) throws -> ModManagerViewModel {
        let install = try makeInstall()
        if !smartModSets.isEmpty {
            try UserSmartModSetStore.saveSmartModSets(
                smartModSets,
                to: StardewInstall.smartModSetStoreURL(
                    forModSetDirectory: install.modSetDirectoryURL
                )
            )
        }
        return makeViewModel(for: install, defaults: try makeIsolatedUserDefaults())
    }
}
