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
        selectedLibraryItemID: String = ModLibrarySelection.initialID
    ) {
        let dependencyGraph = ModDependencyGraph(mods: state.mods)
        let filterContext = ModFilterContext(
            state: state,
            dependencyGraph: dependencyGraph
        )
        let librarySelection = ModLibrarySelection(
            id: ModLibrarySelection.resolvedID(selectedLibraryItemID, in: state)
        )
        let filteredMods = ModFilterEngine.filteredMods(
            context: filterContext,
            librarySelection: librarySelection,
            searchText: searchText
        )
        let selectedMod = Self.selectedMod(in: filteredMods, selectedModIDs: selectedModIDs)

        self.filterContext = filterContext
        self.searchText = searchText
        self.selectedModIDs = selectedModIDs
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
        return librarySelection.isSmartModSet ? .emptySmartModSet : .noInstalledMods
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

    var pendingSourceCleanupOffer: SourceCleanupOffer? {
        state.pendingSourceCleanupOffer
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

    var selectedLibraryItem: ModLibraryItem? {
        librarySelection.item(in: filterContext)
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

    var selectedSet: ModSet? {
        guard let selectedModSetID = librarySelection.selectedModSetID else {
            return nil
        }

        return modSet(withID: selectedModSetID)
    }

    /// Inheritance context for the selected Mod Set, or nil when the selection
    /// is standalone (so the table shows no inheritance indicators).
    var selectedSetInheritanceContext: ModSetInheritanceContext? {
        guard
            let selectedSet,
            let parentID = selectedSet.parentID,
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
            ownDisabledTokens: selectedSet.disabledFolderTokens,
            ownEnabledTokens: selectedSet.enabledFolderTokens
        )
    }

    /// Whether the selected mod can be reverted to its base set state — only
    /// when the selected set inherits, the mod is locally overridden, and mod
    /// states are editable.
    var canRevertSelectedModToBase: Bool {
        guard
            canEditDisplayedModStates,
            let mod = selection.mod,
            let context = selectedSetInheritanceContext
        else {
            return false
        }
        return context.state(for: mod) == .overridden
    }

    var selectedRenamableSet: ModSet? {
        guard let selectedSet, selectedSet.isUserRenamable else {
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

    var canShowDisplayedModStates: Bool {
        canManageMods && librarySelection.selectedModSetID != nil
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

    var canCompareSelectedModSet: Bool {
        selectedSet != nil && canManageMods
    }

    var canPruneExpiredArchives: Bool {
        canPruneExpiredArchives(asOf: Date())
    }

    func canPruneExpiredArchives(asOf date: Date) -> Bool {
        guard state.archiveSummary.archivedModCount > 0,
              let oldestArchiveDate = state.archiveSummary.oldestArchiveDate
        else {
            return false
        }

        return state.archiveSettings.archiveIsExpired(oldestArchiveDate, asOf: date)
    }

    var canShowRestoreHistory: Bool {
        state.archiveSummary.archivedModCount > 0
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
    /// edited, sorted for display. Excludes the set itself and any choice that
    /// would create an inheritance cycle. Smart Mod Sets live in a separate
    /// store and are never included.
    func availableBaseSets(forEditing editingSetID: String?) -> [ModSet] {
        state.modSets
            .filter { candidate in
                guard let editingSetID else {
                    return true
                }
                guard candidate.id != editingSetID else {
                    return false
                }
                return !ModSetResolver.wouldCreateCycle(
                    assigning: candidate.id,
                    to: editingSetID,
                    in: state.modSets
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func modSetIsAlreadyApplied(_ id: String) -> Bool {
        state.selectedModSetID == id && state.appliedModSetID == id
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
