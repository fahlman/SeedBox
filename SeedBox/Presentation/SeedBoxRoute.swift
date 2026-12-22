import Foundation

enum SeedBoxRoute: Hashable, Sendable {
    case library
    case problems
    case warnings
    case errors
    case activity
    case restoreHistory
    case diagnostics
    case smartModSet(SmartModSet)
    case userSmartModSet(id: String)
    case modSet(id: String)
    case mod(id: String)
}

struct SeedBoxRouteDispatcher {
    var state: ModManagerState

    @discardableResult
    func dispatch(
        _ route: SeedBoxRoute,
        presentation: inout ModManagerViewPresentation,
        selectedLibraryItemID: inout String,
        searchText: inout String,
        selectedModIDs: inout Set<String>
    ) -> SeedBoxRouteDispatchResult {
        switch route {
        case .library:
            selectedLibraryItemID = ModLibrarySelection.resolvedID(selectedLibraryItemID, in: state)
            selectedModIDs = []
            presentation.dismissSheet()
            return .handled
        case .problems:
            presentation.sheet = .problems
            return .handled
        case .warnings:
            return dispatch(
                .smartModSet(.warnings),
                presentation: &presentation,
                selectedLibraryItemID: &selectedLibraryItemID,
                searchText: &searchText,
                selectedModIDs: &selectedModIDs
            )
        case .errors:
            return dispatch(
                .smartModSet(.errors),
                presentation: &presentation,
                selectedLibraryItemID: &selectedLibraryItemID,
                searchText: &searchText,
                selectedModIDs: &selectedModIDs
            )
        case .activity:
            presentation.sheet = .activity
            return .handled
        case .restoreHistory:
            presentation.sheet = .restoreHistory
            return .handled
        case .diagnostics:
            return .opensSettings(.diagnostics)
        case .smartModSet(let smartSet):
            selectedLibraryItemID = ModLibrarySelection.smartID(smartSet)
            selectedModIDs = []
            presentation.dismissSheet()
            return .handled
        case .userSmartModSet(let id):
            guard state.userSmartModSets.contains(where: { $0.id == id }) else {
                return .unavailable
            }
            selectedLibraryItemID = ModLibrarySelection.userSmartID(id)
            selectedModIDs = []
            presentation.dismissSheet()
            return .handled
        case .modSet(let id):
            guard let set = state.modSets.first(where: { $0.id == id }) else {
                return .unavailable
            }
            guard state.isUsingModSet(id: id) else {
                return askToSwitch(to: set, presentation: &presentation)
            }
            selectedLibraryItemID = ModLibrarySelection.modSetID(id)
            selectedModIDs = []
            presentation.dismissSheet()
            return .handled
        case .mod(let id):
            guard let mod = state.mods.first(where: { $0.id == id }) else {
                return .unavailable
            }

            let currentSelection = ModLibrarySelection(
                id: ModLibrarySelection.resolvedID(selectedLibraryItemID, in: state)
            )
            let context = ModFilterContext(
                state: state,
                dependencyGraph: ModDependencyGraph(mods: state.mods)
            )
            if !currentSelection.includes(mod, context: context) {
                selectedLibraryItemID = ModLibrarySelection.smartID(.allMods)
            }
            // Text left in the search field would hide the mod as well.
            let foundMods = ModFilterEngine.filteredMods(
                context: context,
                librarySelection: .builtInSmart(.allMods),
                searchText: searchText
            )
            if !foundMods.contains(where: { $0.id == mod.id }) {
                searchText = ""
            }

            selectedModIDs = [mod.id]
            presentation.dismissSheet()
            return .handled
        }
    }

    /// Asks before switching to a set that was opened from outside the window,
    /// because switching turns mods on and off. Until the user agrees, the
    /// window keeps showing what it shows now, so it never names one set while
    /// changes go to another.
    private func askToSwitch(
        to set: ModSet,
        presentation: inout ModManagerViewPresentation
    ) -> SeedBoxRouteDispatchResult {
        // Switching during a problem search would spoil the search.
        guard state.readiness.canManageMods, state.bisectionSession == nil else {
            return .unavailable
        }

        let dependencyWarning = ModDependencyConfirmationFactory.applying(
            set: set,
            in: state.modSets,
            dependencyGraph: ModDependencyGraph(mods: state.mods)
        )
        presentation.dismissSheet()
        // The dependency warning already asks whether to apply the set.
        presentation.alert = dependencyWarning.map(ModManagerAlert.dependency) ?? .switchModSet(set)
        return .handled
    }
}

enum SeedBoxRouteDispatchResult: Equatable, Sendable {
    case handled
    /// The route leads to a section of the Settings window, which only a view
    /// can open.
    case opensSettings(SettingsSection)
    case unavailable
}
