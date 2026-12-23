import Foundation

extension ModManagerService {
    func reloadMods(in state: inout ModManagerState) {
        guard state.readiness.canManageMods else {
            state.mods = []
            state.invalidModFolders = []
            state.archivedMods = []
            state.archiveSummary = ModArchiveSummary()
            state.hasLoadedMods = false
            return
        }

        do {
            let currentInstall = install(for: state)
            let scanResult = try performWithFolderAccess(state: &state) {
                try ModLibrary.scanWithDiagnostics(install: currentInstall)
            }
            state.mods = scanResult.mods
            state.invalidModFolders = scanResult.invalidFolders
            state.hasLoadedMods = true
            updateInterruptedMoveIssue(scanResult.interruptedMove, in: &state)
        } catch is SecurityScopedFolderAccessError {
            state.mods = []
            state.invalidModFolders = []
            state.hasLoadedMods = false
        } catch {
            state.mods = []
            state.invalidModFolders = []
            state.hasLoadedMods = false
            record(AppStrings.Status.couldNotReadMods(error.localizedDescription), severity: .error, in: &state)
        }
    }

    /// Lists an interrupted move under Problems. One that is still being retried
    /// goes away once a scan undoes it. Any other stays until Seed Box quits,
    /// because no later scan finds it again.
    private func updateInterruptedMoveIssue(
        _ interruptedMove: InterruptedMoveIssue?,
        in state: inout ModManagerState
    ) {
        let retriedIssueID = "interrupted-move-retried"
        let previousIssues = state.dataStoreIssues
        state.dataStoreIssues.removeAll { $0.id == retriedIssueID }
        guard let interruptedMove else {
            return
        }

        let issue = DataStoreIssue(
            id: interruptedMove.willRetry ? retriedIssueID : "interrupted-move-\(UUID().uuidString)",
            title: AppStrings.Problems.interruptedMove,
            detail: interruptedMove.detail
        )
        state.dataStoreIssues.append(issue)
        if !previousIssues.contains(issue) {
            record(issue.detail, severity: .error, in: &state)
        }
    }

    func reloadArchivedMods(in state: inout ModManagerState) {
        guard state.readiness.canManageMods else {
            state.archivedMods = []
            state.archiveSummary = ModArchiveSummary()
            return
        }

        do {
            let archiveDirectoryURL = install(for: state).archivedModsDirectoryURL
            state.archivedMods = try ModArchive.archivedMods(in: archiveDirectoryURL)
            state.archiveSummary = try ModArchive.summary(in: archiveDirectoryURL)
        } catch {
            state.archivedMods = []
            state.archiveSummary = ModArchiveSummary()
            record(AppStrings.Status.couldNotReadArchivedMods(error.localizedDescription), severity: .error, in: &state)
        }
    }

    func reloadModSets(in state: inout ModManagerState) {
        guard state.readiness.canManageMods else {
            state.modSets = []
            setSelectedModSetID(ModSetStore.defaultSetID, in: &state)
            state.appliedModSetID = nil
            return
        }

        do {
            let loadResult = try ModSetStore.loadSetsWithIssues(
                install: install(for: state),
                currentMods: state.mods
            )
            let loadedSets = loadResult.sets

            state.modSets = loadedSets
            state.dataStoreIssues.removeAll { $0.id == "mod-sets" }
            if !loadedSets.contains(where: { $0.id == state.selectedModSetID }) {
                setSelectedModSetID(fallbackSelectedModSetID(in: loadedSets), in: &state)
            }
            if let appliedModSetID = state.appliedModSetID,
               !loadedSets.contains(where: { $0.id == appliedModSetID }) {
                state.appliedModSetID = nil
            }
            if let appliedSet = state.appliedModSetID.flatMap({ appliedID in
                loadedSets.first { $0.id == appliedID }
            }), !ModSetResolver.matches(appliedSet, mods: state.mods, in: state.modSets) {
                state.appliedModSetID = nil
            }
            if state.appliedModSetID == nil,
               let selectedSet = state.modSetSelection.selectedSet,
               ModSetResolver.matches(selectedSet, mods: state.mods, in: state.modSets) {
                state.appliedModSetID = selectedSet.id
            }
            if let issue = loadResult.issues.first {
                let detail = AppStrings.Status.couldNotReadModSets(issue.localizedDescription)
                state.dataStoreIssues.append(
                    DataStoreIssue(
                        id: "mod-sets",
                        title: AppStrings.Spotlight.modSetDescription,
                        detail: detail
                    )
                )
                record(
                    detail,
                    severity: .error,
                    in: &state
                )
            }
        } catch {
            state.modSets = []
            state.dataStoreIssues.removeAll { $0.id == "mod-sets" }
            state.dataStoreIssues.append(
                DataStoreIssue(
                    id: "mod-sets",
                    title: AppStrings.Spotlight.modSetDescription,
                    detail: AppStrings.Status.couldNotReadModSets(error.localizedDescription)
                )
            )
            setSelectedModSetID(ModSetStore.defaultSetID, in: &state)
            state.appliedModSetID = nil
            record(AppStrings.Status.couldNotReadModSets(error.localizedDescription), severity: .error, in: &state)
        }
    }

    private func fallbackSelectedModSetID(in sets: [ModSet]) -> String {
        sets.first { $0.id == ModSetStore.defaultSetID }?.id
            ?? sets.first?.id
            ?? ModSetStore.defaultSetID
    }

    func reloadAuditTrail(in state: inout ModManagerState) {
        auditRecorder.reloadTrail(in: &state)
    }

    func automaticallyPruneExpiredArchivedMods(in state: inout ModManagerState) {
        guard state.archiveSettings.automaticallyPrunesExpiredArchives else {
            return
        }

        do {
            let prunedCount = try pruneExpiredArchiveCount(in: state)
            guard prunedCount > 0 else {
                return
            }

            auditArchivesPruned(
                count: prunedCount,
                summary: AppStrings.Status.prunedExpiredArchives(count: prunedCount),
                source: "automatic",
                in: &state
            )
        } catch InterruptedMoveError.undoPending {
            // The scan has already listed it under Problems.
        } catch {
            record(AppStrings.Status.couldNotPruneArchivedMods(error.localizedDescription), severity: .error, in: &state)
        }
    }

    func pruneExpiredArchiveCount(in state: ModManagerState) throws -> Int {
        let currentInstall = install(for: state)
        return try ModArchive.pruneExpiredArchives(
            in: currentInstall,
            olderThan: state.archiveSettings.expirationCutoffDate()
        )
    }
}
