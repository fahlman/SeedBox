import AppKit
import CoreSpotlight
import SwiftUI

struct ModManagerWindow: View {
    var settingsNavigation: SettingsNavigation
    private let viewModel = ModManagerViewModel.shared
    @SceneStorage("modManager.libraryFilter") private var libraryFilter: ModLibraryFilter?
    @SceneStorage("modManager.searchText") private var searchText = ""
    @State private var selectedModIDs = Set<String>()
    /// Whether the library has been read. Until then, the set in use can look like
    /// one that isn't.
    @State private var isReadyForRequests = false

    var body: some View {
        ModManagerView(
            viewModel: viewModel,
            settingsNavigation: settingsNavigation,
            isReadyForRequests: isReadyForRequests,
            searchText: $searchText,
            libraryFilter: $libraryFilter,
            selectedModIDs: $selectedModIDs
        )
        .navigationTitle(windowTitle)
        .task {
            await viewModel.refresh()
            isReadyForRequests = true
            SeedBoxSpotlightIndexer.reindex(from: viewModel.state)
        }
        .onChange(of: viewModel.state.mods.map(\.id)) {
            // Reindex only when mods are added or removed (id is stable across
            // enable/disable), not on every toggle.
            SeedBoxSpotlightIndexer.reindex(from: viewModel.state)
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            openSpotlightResult(activity)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            // Catches state written while Seed Box stayed open in the
            // background — most importantly the SMAPI log from a game session
            // that just ended.
            Task {
                await viewModel.refreshAfterActivation()
            }
        }
        .onChange(of: viewModel.state.selectedModSetID) {
            // Another set was selected, so show it instead of a filter.
            libraryFilter = nil
            selectedModIDs = []
        }
        .onChange(of: viewModel.state.modSets) {
            SeedBoxSpotlightIndexer.reindex(from: viewModel.state)
        }
        .onChange(of: viewModel.state.userSmartModSets) {
            SeedBoxSpotlightIndexer.reindex(from: viewModel.state)
        }
        .onOpenURL { url in
            openSeedBoxSetFile(url)
        }
    }

    /// Imports a `.seedboxset` file the user double-clicked or opened with Seed
    /// Box. The view model owns security-scoped access for every import route.
    private func openSeedBoxSetFile(_ url: URL) {
        guard url.pathExtension.lowercased() == SeedBoxSetDocument.fileExtension else {
            return
        }
        Task {
            await viewModel.importModSet(fromFileAt: url)
        }
    }

    /// Routes a tapped Spotlight result to the matching in-app view.
    private func openSpotlightResult(_ activity: NSUserActivity) {
        guard
            let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
            let route = SeedBoxEntityCatalog.route(forSystemIdentifier: identifier)
        else {
            return
        }
        SeedBoxShortcutRouter.shared.request(route: route)
    }

    private var windowTitle: String {
        ModLibrarySelection(filter: libraryFilter, in: viewModel.state)
            .title(in: viewModel.state)
    }
}

struct SettingsSceneView: View {
    var menuBarCompanion: MenuBarCompanionState
    var settingsNavigation: SettingsNavigation

    var body: some View {
        SettingsView(
            viewModel: ModManagerViewModel.shared,
            settingsNavigation: settingsNavigation,
            menuBarCompanion: menuBarCompanion
        )
    }
}
