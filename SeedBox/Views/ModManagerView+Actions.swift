import Foundation
import SwiftUI

extension ModManagerView {
    @ToolbarContentBuilder
    func toolbarContent(_ presentationState: ModManagerPresentationState) -> some ToolbarContent {
        ModManagerToolbar(
            presentationState: presentationState,
            isShowingModInspector: presentation.isShowingModInspector,
            addModsActivity: presentation.shownAddModsActivity,
            actions: actions
        )
    }

    func commandContext(_ presentationState: ModManagerPresentationState) -> ModManagerCommandContext {
        ModManagerCommandContext(
            presentationState: presentationState,
            isShowingModInspector: presentation.isShowingModInspector,
            actions: actions
        )
    }

    var actions: ModManagerActions {
        ModManagerActions(
            chooseModsFolder: chooseModsFolder,
            addMods: addMods,
            importModSet: importModSet,
            exportModSet: exportModSet,
            refresh: {
                Task {
                    await viewModel.refresh()
                }
            },
            showProblems: {
                openRoute(.problems)
            },
            showActivity: {
                openRoute(.activity)
            },
            showRestoreHistory: {
                openRoute(.restoreHistory)
            },
            showModInspector: showModInspector,
            createModSet: createModSet,
            duplicateSelectedModSet: duplicateSelectedModSet,
            editSelectedModSet: editSelectedModSet,
            deleteSelectedModSet: requestDeleteSelectedModSet,
            compareSelectedModSet: compareSelectedModSet,
            revealModsFolder: viewModel.revealModsFolder,
            revealArchivedModsFolder: viewModel.revealArchivedModsFolder,
            pruneExpiredArchives: pruneExpiredArchives,
            restorePreviousVersion: restorePreviousVersion,
            revealSelectedMod: revealSelectedMod,
            deleteSelectedMod: requestDeleteSelectedMod,
            enableSelectedMods: {
                requestSetMods(presentationState.selectedMods, enabled: true)
            },
            disableSelectedMods: {
                requestSetMods(presentationState.selectedMods, enabled: false)
            }
        )
    }

    func chooseModsFolder() {
        presentation.isChoosingModsFolder = true
    }

    @discardableResult
    func openRoute(_ route: SeedBoxRoute) -> SeedBoxRouteDispatchResult {
        presentation.highlightedModSetID = nil
        let result = SeedBoxRouteDispatcher(state: presentationState.state).dispatch(
            route,
            presentation: &presentation,
            libraryFilter: &libraryFilter,
            searchText: &searchText,
            selectedModIDs: &selectedModIDs
        )
        if case .opensSettings(let section) = result {
            settingsNavigation.requestedSection = section
            openSettings()
        }
        // A route closes the open sheet, but a problem search keeps its own
        // until the search ends.
        updateSheet()
        return result
    }

    func addMods() {
        guard !presentation.isBusyAddingMods else {
            return
        }
        presentation.isAddingMods = true
    }

    func importModSet() {
        presentation.isImportingModSet = true
    }

    func exportModSet() {
        do {
            guard let exportable = try viewModel.exportableSelectedModSet() else {
                return
            }
            presentation.exportedModSet = exportable
            presentation.isExportingModSet = true
        } catch {
            Task {
                await viewModel.recordModSetExportError(error)
            }
        }
    }

    func createModFolder() {
        Task {
            await viewModel.createModFolder()
        }
    }

    func showModInspector() {
        guard presentationState.selection.hasSelectedMod else {
            return
        }

        presentation.isShowingModInspector.toggle()
    }

    func restorePreviousVersion() {
        guard presentationState.canEditDisplayedModStates,
              let selectedMod = presentationState.selection.mod
        else {
            return
        }

        Task {
            await viewModel.restorePreviousVersion(of: selectedMod)
        }
    }

    func restoreArchivedMods(_ archivedMods: [ArchivedModInfo]) {
        guard !archivedMods.isEmpty else {
            return
        }

        presentation.dismissSheet()
        Task {
            let restoredMods = await viewModel.restoreArchivedMods(archivedMods)

            // Register one undo (grouped within this event) that re-archives all
            // the mods this restore brought back.
            if let undoManager {
                for copy in restoredMods {
                    ModUndoRegistrar.registerModRestoration(
                        in: undoManager,
                        viewModel: viewModel,
                        copy: copy,
                        actionName: AppStrings.Undo.restoreMod
                    )
                }
            }
        }
    }

    func deleteArchivedMods(_ archivedMods: [ArchivedModInfo]) {
        guard !archivedMods.isEmpty else {
            return
        }

        presentation.dismissSheet()
        Task {
            await viewModel.deleteArchivedMods(archivedMods)
        }
    }

    func pruneExpiredArchives() {
        Task {
            await viewModel.pruneExpiredArchives()
        }
    }

    func resolveDuplicateGroup(_ id: String) {
        Task {
            await viewModel.resolveDuplicateGroup(id: id)
        }
    }

    func requestSelectModSet(id: String) {
        guard !presentationState.modSetIsAlreadyApplied(id) else {
            return
        }

        guard let set = presentationState.modSet(withID: id) else {
            selectModSet(id: id)
            return
        }

        if let confirmation = ModDependencyConfirmationFactory.applying(
            set: set,
            in: presentationState.state.modSets,
            dependencyGraph: presentationState.dependencyGraph
        ) {
            presentation.alert = .dependency(confirmation)
            return
        }

        selectModSet(id: id)
    }

    /// Moves through the sidebar without applying the Mod Sets on the way.
    func highlightLibraryItem(_ selection: ModLibrarySelection) {
        if case .modSet(let id) = selection, !presentationState.modSetIsAlreadyApplied(id) {
            presentation.highlightedModSetID = id
        } else {
            selectLibraryItem(selection)
        }
    }

    func applyHighlightedModSet() {
        if let set = presentationState.highlightedSet {
            selectLibraryItem(.modSet(set.id))
        }
    }

    func selectLibraryItem(_ selection: ModLibrarySelection) {
        presentation.highlightedModSetID = nil
        switch selection {
        case .filter(let filter):
            showLibrary(filteredBy: filter)
        case .modSet(let id):
            if presentationState.modSetIsAlreadyApplied(id) {
                showLibrary(filteredBy: nil)
                return
            }
            requestSelectModSet(id: id)
        }
    }

    func selectModSet(id: String) {
        let previousSetID = viewModel.state.selectedModSetID
        Task {
            let didApply = await viewModel.selectModSet(id: id)
            // If the set couldn't be applied, the window keeps showing what it
            // showed before.
            if viewModel.state.selectedModSetID == id {
                showLibrary(filteredBy: nil)
            }

            // Register undo only when the switch actually applied.
            if didApply, let undoManager {
                ModUndoRegistrar.registerModSetApply(
                    in: undoManager,
                    viewModel: viewModel,
                    previousSetID: previousSetID,
                    appliedSetID: id
                )
            }
        }
    }

    /// Shows a filter, or without one the selected Mod Set.
    private func showLibrary(filteredBy filter: ModLibraryFilter?) {
        libraryFilter = filter
        selectedModIDs = []
    }

    /// Checks for mod updates once per launch, unless the person turned checks
    /// off in Settings.
    func syncLaunchModUpdateCheck(_ presentationState: ModManagerPresentationState) {
        guard !presentation.hasHandledLaunchModUpdateCheck,
              presentationState.state.hasLoadedMods,
              presentationState.canManageMods
        else {
            return
        }

        presentation.hasHandledLaunchModUpdateCheck = true
        if presentationState.state.checksForModUpdates {
            Task {
                await viewModel.checkForModUpdates()
            }
        }
    }

    func previewMods(from urls: [URL]) {
        guard !presentation.isBusyAddingMods else {
            return
        }

        let requestID = UUID()
        presentation.importPreviewRequestID = requestID
        Task {
            let result = await viewModel.prepareImportPreview(from: urls)
            guard presentation.importPreviewRequestID == requestID else {
                if case .success(let session) = result {
                    session.discardInBackground()
                }
                return
            }

            presentation.importPreviewRequestID = nil
            switch result {
            case .success(let session):
                presentation.waitingImportPreview = session
                updateSheet()
            case .failure:
                // The view model has already recorded why.
                break
            }
        }
    }

    func installPreviewedMods(_ session: ModImportPreviewSession) {
        presentation.dismissSheet()
        presentation.additionsInProgress += 1
        Task {
            await viewModel.addPreviewedMods(session)
            presentation.additionsInProgress -= 1
        }
    }

    /// Shows the activity in the toolbar once it has taken a moment.
    func showAddModsActivity() async {
        let activity = presentation.addModsActivity
        presentation.shownAddModsActivity = nil
        guard activity != nil else {
            return
        }

        do {
            try await Task.sleep(for: AddModsProgress.delay)
            presentation.shownAddModsActivity = activity
        } catch {
            // The activity ended or changed first.
        }
    }

    func installDroppedMods(from urls: [URL]) -> Bool {
        guard presentationState.canAddMods else {
            return false
        }

        let installableURLs = urls.filter(Self.canDropAsModSource)
        guard !installableURLs.isEmpty else {
            return false
        }

        previewMods(from: installableURLs)
        return true
    }

    static func canDropAsModSource(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "zip"
            || url.hasDirectoryPath
            || FileManager.default.directoryExists(at: url)
    }

    func createModSet() {
        presentation.sheet = .modSetEditor(.create)
    }

    func duplicateSelectedModSet() {
        guard let selectedSet = presentationState.selectedSet else {
            return
        }

        presentation.sheet = .modSetEditor(.duplicate(selectedSet))
    }

    func editSelectedModSet() {
        guard let selectedSet = presentationState.selectedEditableSet else {
            return
        }

        presentation.sheet = .modSetEditor(.edit(selectedSet))
    }

    func requestDeleteSelectedModSet() {
        if let selectedSet = presentationState.selectedDeletableSet {
            presentation.alert = .deleteModSet(selectedSet)
        }
    }

    func compareSelectedModSet() {
        guard let comparison = presentationState.selectedModSetComparison else {
            return
        }

        presentation.sheet = .modSetComparison(comparison)
    }

    func revealSelectedMod() {
        guard let selectedMod = presentationState.selection.mod else {
            return
        }

        viewModel.revealMod(selectedMod)
    }

    func requestDeleteSelectedMod() {
        if let selectedMod = presentationState.selection.mod {
            requestDeleteMod(selectedMod)
        }
    }

    func requestDeleteMod(_ mod: ModInfo) {
        if presentationState.canEditDisplayedModStates {
            presentation.alert = .deleteMod(mod)
        }
    }

    /// Opens what Shortcuts, Spotlight, or the menu bar asked for. A request
    /// that launched the app waits for the first load, because until then every
    /// Mod Set and mod looks missing. A request also waits for an alert that is
    /// already open, so it can't replace a question the user hasn't answered.
    func syncAppShortcutRequest() {
        guard viewModel.hasLoadedLibrary, presentation.alert == nil else {
            return
        }
        if let request = SeedBoxShortcutRouter.shared.consumePendingRequest() {
            openRoute(request.route)
        }
        if let route = SeedBoxShortcutRouter.shared.consumePendingRoute() {
            openRoute(route)
        }
    }

    /// Enables or disables mods after asking about mods they need or that need them.
    func requestSetMods(_ mods: [ModInfo], enabled: Bool) {
        let mods = mods.filter { $0.isEnabled != enabled }
        guard presentationState.canEditDisplayedModStates, !mods.isEmpty else {
            return
        }

        let dependencyGraph = presentationState.dependencyGraph
        let confirmation = enabled
            ? ModDependencyConfirmationFactory.enabling(mods, dependencyGraph: dependencyGraph)
            : ModDependencyConfirmationFactory.disabling(mods, dependencyGraph: dependencyGraph)
        if let confirmation {
            presentation.alert = .dependency(confirmation)
        } else {
            setMods(mods, enabled: enabled)
        }
    }

    func setMod(_ mod: ModInfo, enabled: Bool) {
        let previousEnabled = mod.isEnabled
        Task {
            let didChange = await viewModel.setMod(mod, enabled: enabled)

            // Register undo only for an actual change, after it is applied.
            if didChange, let undoManager {
                ModUndoRegistrar.registerModToggle(
                    in: undoManager,
                    viewModel: viewModel,
                    modID: mod.id,
                    restoringTo: previousEnabled,
                    appliedValue: enabled
                )
            }
        }
    }

    /// Reverts a mod's local override back to the base set's state.
    /// Setting the mod to the inherited value lets the set's delta recompute
    /// drop the override automatically.
    func revertModToBase(_ mod: ModInfo) {
        guard
            presentationState.canRevertToBase(mod),
            let context = presentationState.selectedSetInheritanceContext
        else {
            return
        }

        setMod(mod, enabled: context.baseEnabled(for: mod))
    }

    func setMods(_ mods: [ModInfo], enabled: Bool) {
        Task {
            let changes = await viewModel.setMods(mods, enabled: enabled)
            if !changes.isEmpty, let undoManager {
                ModUndoRegistrar.registerModToggles(
                    in: undoManager,
                    viewModel: viewModel,
                    changes: changes
                )
            }
        }
    }

    func performDependencyAction(_ action: DependencyConfirmationAction) {
        presentation.dismissAlert()

        switch action {
        case .setMods(let mods, let enabled):
            setMods(mods, enabled: enabled)
        case .selectModSet(let id):
            selectModSet(id: id)
        }
    }

    func commitModSetEditor(mode: ModSetEditorMode, details: ModSetDetails) async {
        presentation.dismissSheet()
        switch mode {
        case .create:
            if let newSet = await viewModel.createModSet(
                named: details.name,
                parentID: details.parentID
            ),
               let undoManager {
                ModUndoRegistrar.registerModSetExistence(
                    in: undoManager,
                    viewModel: viewModel,
                    set: newSet,
                    deleted: false,
                    actionName: AppStrings.Undo.createModSet
                )
            }
        case .duplicate:
            if let newSet = await viewModel.duplicateSelectedModSet(
                named: details.name,
                parentID: details.parentID
            ),
               let undoManager {
                ModUndoRegistrar.registerModSetExistence(
                    in: undoManager,
                    viewModel: viewModel,
                    set: newSet,
                    deleted: false,
                    actionName: AppStrings.Undo.duplicateModSet
                )
            }
        case .edit(let set):
            let didEdit = await viewModel.updateModSet(
                id: set.id,
                to: details,
                ifCurrently: set.details
            )
            if didEdit, let undoManager {
                ModUndoRegistrar.registerModSetEdit(
                    in: undoManager,
                    viewModel: viewModel,
                    setID: set.id,
                    previousDetails: set.details,
                    newDetails: details
                )
            }
        }
    }

    func removeSelectedModID(_ id: String) {
        selectedModIDs.remove(id)
    }

    /// Shows what went wrong in the last game session. It waits for an alert
    /// that is already open, because Seed Box reports each session only once.
    func syncLastSessionNotice() {
        let notice = presentation.lastSessionNotices.next(
            viewModel.state.pendingLastSessionNotice,
            isAlertOpen: presentation.alert != nil
        )
        guard let notice else {
            return
        }

        presentation.alert = .lastSessionNotice(notice)
    }

    /// Shows what the last action has to say. It waits for an alert that is
    /// already open, and for this window to be the active one, because Settings
    /// shows notices about its own actions.
    func syncActionNotice() {
        guard appearsActive else {
            return
        }
        let notice = presentation.actionNotices.next(
            viewModel.state.pendingActionNotice,
            isAlertOpen: presentation.alert != nil
        )
        guard let notice else {
            return
        }

        presentation.alert = .actionNotice(notice)
        Task {
            await viewModel.dismissActionNotice(notice)
        }
    }

    /// Asks about an opened Mod Set file. It waits for an alert that is already
    /// open, and for the mods, because the question says which are missing.
    func syncModSetImport() {
        guard presentation.alert == nil,
              viewModel.state.hasLoadedMods,
              let pending = viewModel.state.pendingModSetImports
                .first(where: { !presentation.shownModSetImportIDs.contains($0.id) })
        else {
            return
        }

        presentation.shownModSetImportIDs.insert(pending.id)
        presentation.alert = .importModSet(pending)
    }

    func updateSheet() {
        presentation.updateSheet(
            // Without a usable Mods folder the search can't go on, and the person
            // needs the window to choose one.
            isSearchingForProblemMod: viewModel.state.bisectionSession != nil
                && viewModel.state.readiness.canManageMods,
            sourceCleanupOffer: viewModel.state.pendingSourceCleanupOffer
        )
    }

    func startBisection() {
        Task {
            await viewModel.startBisection()
        }
    }
}
