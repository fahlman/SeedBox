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
