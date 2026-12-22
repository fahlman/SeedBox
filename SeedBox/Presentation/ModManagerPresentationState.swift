import Foundation

/// Why the mod list has nothing to show.
enum EmptyModListReason: Equatable {
    case noInstalledMods
    case noSearchResults
    case emptySmartModSet
}

struct ModManagerPresentationState {
    var filterContext: ModFilterContext
    var searchText: String
    var selectedModIDs: Set<String>
    var librarySelection: ModLibrarySelection
    var filteredMods: [ModInfo]
    var selection: ModSelectionState
    /// Whether Seed Box is still checking or adding mods that someone chose.
    var isBusyAddingMods: Bool
    /// The Mod Set that the keyboard reached in the sidebar, while the window
    /// still shows the one in use. There is none once that set is in use itself,
    /// for example after an undo.
    var highlightedSet: ModSet?

    var state: ModManagerState {
        filterContext.state
    }

    var dependencyGraph: ModDependencyGraph {
        filterContext.dependencyGraph
    }

    init(
        state: ModManagerState,
        searchText: String,
        selectedModIDs: Set<String>,
        libraryFilter: ModLibraryFilter? = nil,
        isBusyAddingMods: Bool = false,
        highlightedModSetID: ModSet.ID? = nil
    ) {
        let dependencyGraph = ModDependencyGraph(mods: state.mods)
        let filterContext = ModFilterContext(
            state: state,
            dependencyGraph: dependencyGraph
        )
        let librarySelection = ModLibrarySelection(filter: libraryFilter, in: state)
        let filteredMods = ModFilterEngine.filteredMods(
            context: filterContext,
            librarySelection: librarySelection,
            searchText: searchText
        )
        let selectedMod = Self.selectedMod(in: filteredMods, selectedModIDs: selectedModIDs)

        self.filterContext = filterContext
        self.searchText = searchText
        self.selectedModIDs = selectedModIDs
        self.isBusyAddingMods = isBusyAddingMods
        highlightedSet = state.modSets.first {
            $0.id == highlightedModSetID && !state.isUsingModSet(id: $0.id)
        }
        self.librarySelection = librarySelection
        self.filteredMods = filteredMods
        selection = ModSelectionState(
            selectedModIDs: selectedModIDs,
            selectedMod: selectedMod,
            state: state,
            dependencyGraph: dependencyGraph
        )
    }

    var readiness: ModManagerReadiness {
        state.readiness
    }

    var modSetSelection: ModSetSelectionState {
        state.modSetSelection
    }

    var statusLineMessage: String {
        state.statusLineMessage
    }

    var statusLineSeverity: StatusEvent.Severity {
        state.statusLineSeverity
    }

    /// Nil while there are mods to list.
    var emptyModListReason: EmptyModListReason? {
        guard filteredMods.isEmpty else {
            return nil
        }
        if !state.mods.isEmpty, searchText.trimmedNonEmpty != nil {
            return .noSearchResults
        }
        return isShowingModSet ? .noInstalledMods : .emptySmartModSet
    }

    var archiveSummary: ModArchiveSummary {
        state.archiveSummary
    }

    var archiveRetentionDays: Int {
        state.archiveSettings.normalizedRetentionDays
    }

    var auditTrail: AuditTrailState {
        state.auditTrail
    }

    var problemSummary: ModProblemSummary {
        ModProblemSummary(
            dependencyIssues: state.dependencyIssues,
            invalidFolders: state.invalidModFolders,
            duplicateGroups: state.duplicateGroups,
            smapiVersionIssues: state.smapiVersionIssues,
            detectedSMAPIVersion: state.detectedSMAPIVersion
        )
    }

    var builtInSmartModSetItems: [ModLibraryItem] {
        ModLibrarySelection.builtInSmartItems(in: filterContext)
    }

    var userSmartModSetItems: [ModLibraryItem] {
        ModLibrarySelection.userSmartItems(in: filterContext)
    }

    var modSetItems: [ModLibraryItem] {
        ModLibrarySelection.modSetItems(in: filterContext)
    }

    private var isShowingModSet: Bool {
        if case .modSet = librarySelection {
            return true
        }
        return false
    }

    /// The Mod Set the window shows, or nil while it shows a filter instead.
    private var shownSet: ModSet? {
        isShowingModSet ? modSetSelection.selectedSet : nil
    }

    /// The Mod Set that commands and checkboxes change. There is none while the
    /// sidebar highlights another set than the window shows, because a command
    /// such as Delete Mod Set would reach the wrong one.
    var selectedSet: ModSet? {
        highlightedSet == nil ? shownSet : nil
    }

    /// What the sidebar highlights.
    var sidebarSelection: ModLibrarySelection {
        highlightedSet.map { .modSet($0.id) } ?? librarySelection
    }

    /// Inheritance context for the selected Mod Set, or nil when the selection
    /// is standalone (so the table shows no inheritance indicators).
    var selectedSetInheritanceContext: ModSetInheritanceContext? {
        guard
            let shownSet,
            let parentID = shownSet.parentID,
            let parent = state.modSets.first(where: { $0.id == parentID })
        else {
            return nil
        }

        let parentDisabledTokens = ModSetResolver
            .resolve(parent, in: state.modSets)
            .disabledFolderTokens
        return ModSetInheritanceContext(
            baseSetName: parent.name,
            parentDisabledTokens: parentDisabledTokens,
            ownDisabledTokens: shownSet.disabledFolderTokens,
            ownEnabledTokens: shownSet.enabledFolderTokens
        )
    }

    /// Whether a mod can be reverted to its base set state — only when the
    /// selected set inherits, the mod is locally overridden, and mod states are
    /// editable.
    func canRevertToBase(_ mod: ModInfo) -> Bool {
        guard
            canEditDisplayedModStates,
            let context = selectedSetInheritanceContext
        else {
            return false
        }
        return context.state(for: mod) == .overridden
    }

    var selectedEditableSet: ModSet? {
        guard let selectedSet, selectedSet.isUserEditable else {
            return nil
        }

        return selectedSet
    }

    var selectedDeletableSet: ModSet? {
        guard let selectedSet, selectedSet.isUserDeletable else {
            return nil
        }

        return selectedSet
    }

    var canManageMods: Bool {
        readiness.canManageMods
    }

    var canAddMods: Bool {
        canManageMods && !isBusyAddingMods
    }

    var canShowDisplayedModStates: Bool {
        canManageMods && isShowingModSet
    }

    var canEditDisplayedModStates: Bool {
        canManageMods && (selectedSet?.isUserEditable ?? false)
    }

    var canShowProblems: Bool {
        state.hasProblems
    }

    var canShowActivity: Bool {
        !state.auditTrail.recentEntries.isEmpty
    }

    /// The sets that come with Seed Box follow the installed mods. Before those
    /// are read, such a set, or one based on it, seems to have every mod on.
    var canCompareSelectedModSet: Bool {
        selectedSet != nil && canManageMods && state.hasLoadedMods
    }

    var canExportSelectedModSet: Bool {
        canCompareSelectedModSet
    }

    var canPruneExpiredArchives: Bool {
        canPruneExpiredArchives(asOf: Date())
    }

    func canPruneExpiredArchives(asOf date: Date) -> Bool {
        guard state.hasArchivedMods,
              let oldestArchiveDate = state.archiveSummary.oldestArchiveDate
        else {
            return false
        }

        return state.archiveSettings.archiveIsExpired(oldestArchiveDate, asOf: date)
    }

    var canShowRestoreHistory: Bool {
        state.hasArchivedMods
    }

    var canRestorePreviousVersion: Bool {
        canEditDisplayedModStates && selection.canRestorePreviousVersion
    }

    var canRevealSelectedMod: Bool {
        canManageMods && selection.hasSelectedMod
    }

    var canDeleteSelectedMod: Bool {
        canEditDisplayedModStates && selection.hasSelectedMod
    }

    /// The selected mods that the list shows. A search can hide some of them.
    var selectedMods: [ModInfo] {
        filteredMods.filter { selectedModIDs.contains($0.id) }
    }

    /// Whether a selected mod isn't on or off yet, as `enabled` says.
    func canSetSelectedMods(enabled: Bool) -> Bool {
        canEditDisplayedModStates && selectedMods.contains { $0.isEnabled != enabled }
    }

    var canShowModInspector: Bool {
        canManageMods && selection.hasSelectedMod
    }

    var selectedModSetComparison: ModSetComparison? {
        guard let selectedSet else {
            return nil
        }

        return ModManagerInsights.comparison(
            for: selectedSet,
            currentMods: state.mods,
            in: state.modSets
        )
    }

    func modSet(withID id: String) -> ModSet? {
        state.modSets.first { $0.id == id }
    }

    /// Mod Sets eligible to serve as a base (parent) for a set being created or
    /// edited, sorted for display. Smart Mod Sets live in a separate store and
    /// are never included.
    func availableBaseSets(forEditing editingSetID: String?) -> [ModSet] {
        ModSetResolver.availableBaseSets(for: editingSetID, in: state.modSets)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The names of the sets that use `set` as their base, sorted for display.
    func dependentSetNames(of set: ModSet) -> [String] {
        ModSetResolver.sets(directlyInheritingFrom: set.id, in: state.modSets)
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func modSetIsAlreadyApplied(_ id: String) -> Bool {
        state.isUsingModSet(id: id)
    }

    private static func selectedMod(
        in filteredMods: [ModInfo],
        selectedModIDs: Set<String>
    ) -> ModInfo? {
        guard selectedModIDs.count == 1,
              let selectedModID = selectedModIDs.first
        else {
            return nil
        }

        return filteredMods.first { $0.id == selectedModID }
    }
}

struct ModProblemSummary {
    var dependencyIssues: [ModInfo]
    var invalidFolders: [InvalidModFolder]
    var duplicateGroups: [ModDuplicateGroup]
    var smapiVersionIssues: [ModInfo]
    var detectedSMAPIVersion: String?
}

struct ModSelectionState {
    var selectedModIDs: Set<String>
    var mod: ModInfo?
    var dependencyStatuses: [ModDependencyStatus]
    var dependents: [ModInfo]
    var previousArchivedVersion: ArchivedModInfo?
    var archivedVersions: [ArchivedModInfo]
    var duplicateGroups: [ModDuplicateGroup]
    var availableUpdate: ModAvailableUpdate?
    var dependencyPageURLs: [String: URL]
    var lastSessionIssue: LastSessionModIssue?

    init(
        selectedModIDs: Set<String>,
        selectedMod: ModInfo?,
        state: ModManagerState,
        dependencyGraph: ModDependencyGraph
    ) {
        self.selectedModIDs = selectedModIDs
        mod = selectedMod

        if let selectedMod {
            dependencyStatuses = dependencyGraph.dependencyStatuses(for: selectedMod)
            dependents = dependencyGraph.dependents(of: selectedMod)
            previousArchivedVersion = ModArchive.previousVersion(for: selectedMod, in: state.archivedMods)
            archivedVersions = ModArchive.archivedVersions(for: selectedMod, in: state.archivedMods)
            duplicateGroups = state.duplicateGroups.filter { group in
                group.mods.contains { $0.id == selectedMod.id }
            }
            availableUpdate = state.availableUpdate(for: selectedMod)
            dependencyPageURLs = state.knownModPageURLs.filter { id, _ in
                selectedMod.dependencyRequirements.contains { requirement in
                    requirement.normalizedUniqueID == id
                }
            }
            lastSessionIssue = state.lastSessionIssues.first { $0.mod.id == selectedMod.id }
        } else {
            dependencyStatuses = []
            dependents = []
            previousArchivedVersion = nil
            archivedVersions = []
            duplicateGroups = []
            availableUpdate = nil
            dependencyPageURLs = [:]
            lastSessionIssue = nil
        }
    }

    var hasSelectedMod: Bool {
        mod != nil
    }

    var canRestorePreviousVersion: Bool {
        previousArchivedVersion != nil
    }
}
