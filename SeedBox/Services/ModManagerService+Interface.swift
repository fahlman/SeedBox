import Foundation

struct ModManagerServiceResult<Value: Sendable>: Sendable {
    var state: ModManagerState
    var value: Value
}

/// The actor's public surface. Each method runs against the actor's canonical
/// `state`, commits the result, and returns the committed snapshot for the
/// caller to mirror.
extension ModManagerService {
    func refresh() -> ModManagerState {
        var nextState = reconcileWithLastReadMods(
            from: stateStore.stateByRestoringSavedFolder(from: state)
        )
        prepareLastSessionNotice(in: &nextState)
        return commit(nextState)
    }

    /// Refreshes state when the user returns to the app, catching changes —
    /// most importantly a new SMAPI log — written while Seed Box stayed open.
    /// It can find a new mod before the watcher or the first refresh does, and
    /// neither would then see it as new, so it reconciles the folder as well.
    func refreshAfterActivation() -> ModManagerState {
        var nextState = reconcileModsFolderChange(from: state).state
        prepareLastSessionNotice(in: &nextState)
        return commit(nextState)
    }

    /// Announces a problematic game session once. The dedupe key is the log's
    /// creation date, which is stable while the game appends to the log, so
    /// repeated activations during one session never re-announce.
    private func prepareLastSessionNotice(in state: inout ModManagerState) {
        guard let report = state.lastSessionReport,
              let sessionDate = report.sessionStartedAt ?? report.generatedAt
        else {
            return
        }

        // The stored date round-trips through UserDefaults as a Double, so
        // exact equality can miss by a floating-point ulp.
        if let announcedDate = stateStore.announcedLogSessionDate,
           abs(announcedDate.timeIntervalSince1970 - sessionDate.timeIntervalSince1970) < 0.001 {
            return
        }

        let issues = state.lastSessionIssues
        guard !issues.isEmpty else {
            return
        }

        stateStore.announcedLogSessionDate = sessionDate
        state.pendingLastSessionNotice = LastSessionNotice(
            sessionDate: report.generatedAt ?? sessionDate,
            skippedModCount: issues.filter { $0.skippedReason != nil }.count,
            erroringModCount: issues.filter { $0.errorCount > 0 }.count
        )
    }

    func dismissLastSessionNotice() -> ModManagerState {
        guard state.pendingLastSessionNotice != nil else {
            return state
        }

        var nextState = state
        nextState.pendingLastSessionNotice = nil
        return commit(nextState)
    }

    /// Reconciles a folder change reported by the watcher. The watcher also
    /// fires for the app's own mutations, so instead of a timing window the
    /// rescan is compared against the current state: only a real difference
    /// counts as an external change worth surfacing.
    func reconcileObservedModsFolderChange() -> (state: ModManagerState, didObserveExternalChange: Bool) {
        let result = reconcileModsFolderChange(from: state)
        return (commit(result.state), result.didObserveExternalChange)
    }

    private func reconcileModsFolderChange(
        from previousState: ModManagerState
    ) -> (state: ModManagerState, didObserveExternalChange: Bool) {
        // Until the folder has been read, the state lists no mods. Comparing
        // with that would count every mod as new and turn it on.
        guard previousState.hasLoadedMods else {
            let reconciled = reconcileWithLastReadMods(from: previousState)
            return (reconciled, reconciled.mods != previousState.mods)
        }

        var refreshed = refreshedState(from: previousState)
        let addedMods = addedMods(in: refreshed, comparedTo: previousState)

        guard addedMods.isEmpty else {
            let reconciled = reconcileAddedMods(
                addedMods,
                source: .watchedFolder,
                shouldEnable: shouldEnableAddedMods(in: previousState),
                appliedModSetID: previousState.appliedModSetID,
                in: refreshed
            )
            return (reconciled, true)
        }

        // Mods that couldn't be read haven't changed, and the message says why.
        let couldNotReadMods = refreshed.readiness.canManageMods && !refreshed.hasLoadedMods
        let didObserveExternalChange = !couldNotReadMods
            && (refreshed.mods != previousState.mods
                || refreshed.invalidModFolders != previousState.invalidModFolders)
        if didObserveExternalChange {
            record(AppStrings.Status.modsFolderChangedRefreshed, in: &refreshed)
        }
        return (refreshed, didObserveExternalChange)
    }

    /// Reconciles the folder with the mods it held when it was last read, which
    /// may have been before Seed Box quit.
    func reconcileWithLastReadMods(from state: ModManagerState) -> ModManagerState {
        var reconciled = if stateStore.hasLastKnownModFolderTokens {
            reconcileStartupModsFolderChange(
                from: state,
                previousModFolderTokens: stateStore.lastKnownModFolderTokens,
                appliedModSetID: stateStore.lastAppliedModSetID
            )
        } else {
            refreshedState(from: state)
        }
        if !state.hasLoadedMods, reconciled.hasLoadedMods,
           state.activityStatus?.severity == .error,
           reconciled.activityStatus == state.activityStatus {
            // The message that the last read failed is out of date.
            record(AppStrings.Status.modsFolderChangedRefreshed, in: &reconciled)
        }
        return reconciled
    }

    func chooseModsFolder(_ selectedURL: URL) -> ModManagerState {
        commit(chooseModsFolder(selectedURL, from: state))
    }

    func createModFolder() -> ModManagerState {
        commit(createModFolder(from: state))
    }

    func addPreviewedMods(_ preview: ModImportPreview) -> ModManagerState {
        commit(
            addPreviewedMods(
                preview,
                sourceCleanupSettings: stateStore.sourceCleanupSettings,
                in: state
            )
        )
    }

    func setModResult(
        id: ModInfo.ID,
        enabled: Bool,
        expectedEnabled: Bool? = nil
    ) -> ModManagerServiceResult<Bool> {
        guard let mod = state.mods.first(where: { $0.id == id }),
              expectedEnabled == nil || mod.isEnabled == expectedEnabled
        else {
            return ModManagerServiceResult(state: state, value: false)
        }

        let nextState = commit(setMod(mod, enabled: enabled, in: state))
        let didChange = mod.isEnabled != enabled
            && nextState.mods.first(where: { $0.id == id })?.isEnabled == enabled
        return ModManagerServiceResult(state: nextState, value: didChange)
    }

    func setModsResult(
        ids: [ModInfo.ID],
        enabled: Bool,
        expectedStates: [ModInfo.ID: Bool]? = nil
    ) -> ModManagerServiceResult<[ModEnabledStateMutation]> {
        let requestedIDs = Set(ids)
        let mods = state.mods.filter { requestedIDs.contains($0.id) }
        guard mods.count == requestedIDs.count else {
            return ModManagerServiceResult(
                state: recordFailure(CocoaError(.fileNoSuchFile).localizedDescription),
                value: []
            )
        }
        let before = Dictionary(uniqueKeysWithValues: mods.map { ($0.id, $0.isEnabled) })
        if let expectedStates {
            guard expectedStates.count == requestedIDs.count,
                  expectedStates.allSatisfy({ before[$0.key] == $0.value })
            else {
                return ModManagerServiceResult(state: state, value: [])
            }
        }

        let nextState = commit(setMods(mods, enabled: enabled, in: state))
        let changes = ids.compactMap { id -> ModEnabledStateMutation? in
            guard let previousEnabled = before[id],
                  previousEnabled != enabled,
                  nextState.mods.first(where: { $0.id == id })?.isEnabled == enabled
            else {
                return nil
            }
            return ModEnabledStateMutation(
                modID: id,
                previousEnabled: previousEnabled,
                appliedEnabled: enabled
            )
        }
        return ModManagerServiceResult(state: nextState, value: changes)
    }

    func deleteModResult(id: ModInfo.ID) -> ModManagerServiceResult<Bool> {
        guard let mod = state.mods.first(where: { $0.id == id }) else {
            return ModManagerServiceResult(
                state: recordFailure(CocoaError(.fileNoSuchFile).localizedDescription),
                value: false
            )
        }

        let nextState = commit(deleteMod(mod, in: state))
        return ModManagerServiceResult(
            state: nextState,
            value: !nextState.mods.contains { $0.id == id }
        )
    }

    private func restoreArchivedMods(ids: [ArchivedModInfo.ID]) -> ModManagerState {
        let requestedIDs = Set(ids)
        let archivedMods = state.archivedMods.filter { requestedIDs.contains($0.id) }
        guard archivedMods.count == requestedIDs.count else {
            return recordFailure(CocoaError(.fileNoSuchFile).localizedDescription)
        }
        return commit(restoreArchivedMods(archivedMods, in: state))
    }

    func restoreArchivedModsResult(
        ids: [ArchivedModInfo.ID]
    ) -> ModManagerServiceResult<[String]> {
        loadModsIfNeeded()
        let requestedIDs = Set(ids)
        let candidates = state.archivedMods.filter { requestedIDs.contains($0.id) }
        let installedTokens = Set(state.mods.map { $0.enabledFolderName.normalizedFolderToken })
        let nextState = restoreArchivedMods(ids: ids)
        let restoredFolderNames = candidates.compactMap { archivedMod -> String? in
            let token = archivedMod.enabledFolderName.normalizedFolderToken
            guard !installedTokens.contains(token),
                  nextState.mods.contains(where: {
                      $0.enabledFolderName.normalizedFolderToken == token
                  })
            else {
                return nil
            }
            return archivedMod.enabledFolderName
        }
        return ModManagerServiceResult(state: nextState, value: restoredFolderNames)
    }

    func restoreMostRecentDeletedModResult(
        folderName: String
    ) -> ModManagerServiceResult<Bool> {
        let token = folderName.normalizedFolderToken
        guard let archive = state.archivedMods
            .filter({
                $0.reason == .deleted
                    && $0.enabledFolderName.normalizedFolderToken == token
            })
            .max(by: {
                ($0.archivedDate ?? .distantPast)
                    < ($1.archivedDate ?? .distantPast)
            })
        else {
            return ModManagerServiceResult(state: state, value: false)
        }

        let result = restoreArchivedModsResult(ids: [archive.id])
        return ModManagerServiceResult(
            state: result.state,
            value: result.value.contains {
                $0.normalizedFolderToken == token
            }
        )
    }

    func deleteInstalledModResult(
        folderName: String
    ) -> ModManagerServiceResult<Bool> {
        let token = folderName.normalizedFolderToken
        guard let mod = state.mods.first(where: {
            $0.enabledFolderName.normalizedFolderToken == token
        }) else {
            return ModManagerServiceResult(state: state, value: false)
        }
        return deleteModResult(id: mod.id)
    }

    func deleteArchivedMods(ids: [ArchivedModInfo.ID]) -> ModManagerState {
        let requestedIDs = Set(ids)
        let archivedMods = state.archivedMods.filter { requestedIDs.contains($0.id) }
        guard archivedMods.count == requestedIDs.count else {
            return recordFailure(CocoaError(.fileNoSuchFile).localizedDescription)
        }
        return commit(deleteArchivedMods(archivedMods, in: state))
    }

    func resolveDuplicateGroup(id: String) -> ModManagerState {
        commit(resolveDuplicateGroup(id: id, in: state))
    }

    func restorePreviousVersion(ofModWithID id: ModInfo.ID) -> ModManagerState {
        guard let mod = state.mods.first(where: { $0.id == id }) else {
            return recordFailure(CocoaError(.fileNoSuchFile).localizedDescription)
        }
        guard let archivedMod = ModArchive.previousVersion(for: mod, in: state.archivedMods) else {
            return recordFailure(AppStrings.Status.noPreviousVersionAvailable(mod.displayName))
        }

        return restoreArchivedMods(ids: [archivedMod.id])
    }

    func pruneExpiredArchives() -> ModManagerState {
        commit(pruneExpiredArchives(in: state))
    }

    func createModSetResult(
        named name: String,
        from sourceSet: ModSet? = nil,
        parentID: String? = nil
    ) -> ModManagerServiceResult<ModSet?> {
        addedModSetResult {
            createModSet(named: name, from: sourceSet, parentID: parentID, in: $0)
        }
    }

    func duplicateSelectedModSetResult(
        named name: String,
        parentID: String? = nil
    ) -> ModManagerServiceResult<ModSet?> {
        addedModSetResult {
            duplicateSelectedModSet(named: name, parentID: parentID, in: $0)
        }
    }

    private func addedModSetResult(
        _ addModSet: (ModManagerState) -> ModManagerState
    ) -> ModManagerServiceResult<ModSet?> {
        loadModsIfNeeded()
        let existingIDs = Set(state.modSets.map(\.id))
        let nextState = commit(addModSet(state))
        // Adding a set also selects it. Another one that is new to the list can
        // be a file that someone just put in the folder.
        let selectedSet = nextState.modSetSelection.selectedSet
        return ModManagerServiceResult(
            state: nextState,
            value: selectedSet.flatMap { existingIDs.contains($0.id) ? nil : $0 }
        )
    }

    /// Reads the mods if the state doesn't list them, so that what a change did
    /// can be told by comparing the lists before and after it.
    private func loadModsIfNeeded() {
        if !state.hasLoadedMods {
            _ = commit(reconcileWithLastReadMods(from: state))
        }
    }

    func updateModSetResult(
        id: ModSet.ID,
        to details: ModSetDetails,
        expectedDetails: ModSetDetails? = nil
    ) -> ModManagerServiceResult<Bool> {
        guard let before = state.modSets.first(where: { $0.id == id })?.details,
              expectedDetails == nil || before == expectedDetails
        else {
            return ModManagerServiceResult(state: state, value: false)
        }

        let nextState = commit(updateModSet(id: id, to: details, in: state))
        let didChange = before != details
            && nextState.modSets.first(where: { $0.id == id })?.details == details
        return ModManagerServiceResult(state: nextState, value: didChange)
    }

    func selectModSetResult(
        id: String,
        expectedSelectedSetID: String? = nil
    ) -> ModManagerServiceResult<Bool> {
        let beforeID = state.selectedModSetID
        guard expectedSelectedSetID == nil || beforeID == expectedSelectedSetID else {
            return ModManagerServiceResult(state: state, value: false)
        }

        let nextState = commit(selectModSet(id: id, in: state))
        return ModManagerServiceResult(
            state: nextState,
            value: beforeID != id && nextState.selectedModSetID == id
        )
    }

    func restoreSelectedModSet(id: String) -> ModManagerState {
        guard state.selectedModSetID != id else {
            return state
        }

        var nextState = state
        nextState.selectedModSetID = id
        return commit(nextState)
    }

    func deleteModSetResult(id: ModSet.ID) -> ModManagerServiceResult<Bool> {
        guard let set = state.modSets.first(where: { $0.id == id }) else {
            return ModManagerServiceResult(
                state: recordFailure(CocoaError(.fileNoSuchFile).localizedDescription),
                value: false
            )
        }

        let nextState = commit(deleteModSet(set, in: state))
        return ModManagerServiceResult(
            state: nextState,
            value: !nextState.modSets.contains { $0.id == id }
        )
    }

    func restoreModSetResult(
        _ set: ModSet,
        dependents: [ModSet]
    ) -> ModManagerServiceResult<Bool> {
        loadModsIfNeeded()
        let existed = state.modSets.contains { $0.id == set.id }
        let nextState = commit(restoreModSet(set, dependents: dependents, in: state))
        return ModManagerServiceResult(
            state: nextState,
            value: !existed && nextState.modSets.contains { $0.id == set.id }
        )
    }

    func reviewModSetImport(fromFileAt url: URL) -> ModManagerState {
        commit(reviewModSetImport(fromFileAt: url, in: state))
    }

    /// Ends the review of a Mod Set file, adding the set if the person agreed.
    func finishModSetImport(
        id: PendingModSetImport.ID,
        adding shouldAdd: Bool
    ) -> ModManagerState {
        guard let pending = state.pendingModSetImports.first(where: { $0.id == id }) else {
            return state
        }

        var nextState = state
        nextState.pendingModSetImports.removeAll { $0.id == id }
        return commit(
            shouldAdd ? importModSet(from: pending.document, in: nextState) : nextState
        )
    }

    func moveSourceFilesToTrash(
        for offer: SourceCleanupOffer,
        remembersChoice: Bool = false
    ) -> ModManagerState {
        if remembersChoice {
            stateStore.moveModFilesToTrashAfterAddingMods = true
            stateStore.suppressAddModsSuccessNotification = true
        }

        var nextState = moveSourceFilesToTrash(for: offer, in: state)
        mirrorSettings(in: &nextState)
        return commit(nextState)
    }

    func keepSourceFiles(for offer: SourceCleanupOffer, remembersChoice: Bool) -> ModManagerState {
        if remembersChoice {
            stateStore.moveModFilesToTrashAfterAddingMods = false
            stateStore.suppressAddModsSuccessNotification = true
        }

        var nextState = state
        mirrorSettings(in: &nextState)
        nextState.pendingSourceCleanupOffer = nil
        return commit(nextState)
    }

    func dismissSourceCleanupOffer() -> ModManagerState {
        guard state.pendingSourceCleanupOffer != nil else {
            return state
        }

        var nextState = state
        nextState.pendingSourceCleanupOffer = nil
        return commit(nextState)
    }

    func setMoveModFilesToTrashAfterAddingMods(_ isEnabled: Bool) -> ModManagerState {
        stateStore.moveModFilesToTrashAfterAddingMods = isEnabled
        return commitSettingsMirror()
    }

    func setSuppressAddModsSuccessNotification(_ isEnabled: Bool) -> ModManagerState {
        stateStore.suppressAddModsSuccessNotification = isEnabled
        return commitSettingsMirror()
    }

    func setAutomaticallyPrunesExpiredArchives(_ isEnabled: Bool) -> ModManagerState {
        stateStore.automaticallyPrunesExpiredArchives = isEnabled
        return commitSettingsMirror()
    }

    func setArchiveRetentionDays(_ days: Int) -> ModManagerState {
        stateStore.archiveRetentionDays = days
        return commitSettingsMirror()
    }

    func recordActivity(_ message: String) -> ModManagerState {
        var nextState = state
        record(message, in: &nextState)
        return commit(nextState)
    }

    func recordFailure(_ message: String) -> ModManagerState {
        var nextState = state
        recordFailure(message, in: &nextState)
        return commit(nextState)
    }

    func recordBackgroundProblem(_ message: String) -> ModManagerState {
        var nextState = state
        recordBackgroundProblem(message, in: &nextState)
        return commit(nextState)
    }

    /// Clears the notice once a window shows it. A newer notice stays.
    func dismissActionNotice(id: ActionNotice.ID) -> ModManagerState {
        guard state.pendingActionNotice?.id == id else {
            return state
        }

        var nextState = state
        nextState.pendingActionNotice = nil
        return commit(nextState)
    }

    /// Called when a main-actor collaborator (Finder reveal, import preview)
    /// hit a folder-access failure.
    func noteFolderAccessLost(message: String?) -> ModManagerState {
        var nextState = state
        nextState.hasSavedFolderAccess = false
        if let message {
            recordFailure(message, in: &nextState)
        }
        return commit(nextState)
    }

    /// Copies every preference-backed setting from the store into the state,
    /// so the state stays the single source the UI reads.
    func mirrorSettings(in state: inout ModManagerState) {
        state.archiveSettings = stateStore.archiveSettings
        state.sourceCleanupSettings = stateStore.sourceCleanupSettings
        state.checksForModUpdates = stateStore.checksForModUpdates
    }

    private func commitSettingsMirror() -> ModManagerState {
        var nextState = state
        mirrorSettings(in: &nextState)
        return commit(nextState)
    }
}
