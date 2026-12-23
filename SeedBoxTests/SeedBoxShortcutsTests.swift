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
        let entity = ModSetEntity(modSet: ModSet(id: "favorites", name: "Favorites", disabledFolderNames: []))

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

    func testLibraryLoadsOnceBeforeRequestsAreHandled() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)
        let viewModel = makeViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults(),
            modsFolderMonitor: SpyModsFolderMonitor()
        )
        XCTAssertFalse(viewModel.hasLoadedLibrary)
        XCTAssertTrue(viewModel.state.modSets.isEmpty)

        await viewModel.chooseModsFolder(install.modDirectoryURL)
        XCTAssertFalse(viewModel.hasLoadedLibrary, "Only a finished refresh counts as loaded.")

        await viewModel.loadLibraryIfNeeded()
        XCTAssertTrue(viewModel.hasLoadedLibrary)
        XCTAssertFalse(viewModel.state.modSets.isEmpty)

        // Later requests use what is loaded. The folder watcher finds changes.
        try makeInstalledMod(name: "Automate", in: install)
        await viewModel.loadLibraryIfNeeded()
        XCTAssertEqual(viewModel.state.mods.map(\.displayName), ["Content Patcher"])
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

    func testShortcutRouterStoresAndConsumesPendingRequest() {
        let router = SeedBoxShortcutRouter(notificationCenter: NotificationCenter())

        router.request(.showProblems)

        XCTAssertEqual(router.consumePendingRequest(), .showProblems)
        XCTAssertNil(router.consumePendingRequest())
    }

    func testShortcutRouterKeepsLatestPendingRequest() {
        let router = SeedBoxShortcutRouter(notificationCenter: NotificationCenter())

        router.request(.showProblems)
        router.request(.showRestoreHistory)

        XCTAssertEqual(router.consumePendingRequest(), .showRestoreHistory)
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
