import Foundation

actor ModManagerService {
    let folderAccessCoordinator: ModManagerFolderAccessCoordinator
    let auditRecorder: ModManagerAuditRecorder
    let folders: AppFolders
    let stateStore: ModManagerStateStore
    let sourceFileTrash: SourceFileTrashing
    let updateChecker: ModUpdateChecking
    /// Separate read-only grant for SMAPI's log folder, which lives outside
    /// the managed Mods folder.
    let smapiLogFolderAccess: SecurityScopedFolderAccess

    /// The canonical app state. Every mutation runs on this actor against the
    /// current value, so overlapping operations can never lose each other's
    /// updates.
    private(set) var state: ModManagerState
    private var nextRevision: UInt64
    var activeUpdateCheckID: UUID?

    init(
        folderAccess: SecurityScopedFolderAccess,
        smapiLogFolderAccess: SecurityScopedFolderAccess,
        stateStore: ModManagerStateStore,
        initialState: ModManagerState,
        folders: AppFolders,
        auditLogURL: URL? = nil,
        sourceFileTrash: SourceFileTrashing,
        updateChecker: ModUpdateChecking
    ) {
        folderAccessCoordinator = ModManagerFolderAccessCoordinator(folderAccess: folderAccess)
        self.smapiLogFolderAccess = smapiLogFolderAccess
        self.stateStore = stateStore
        state = initialState
        nextRevision = initialState.revision
        self.folders = folders
        let auditLogURL = auditLogURL
            ?? StardewInstall.auditLogURL(forModSetDirectory: folders.modSetDirectory)
        auditRecorder = ModManagerAuditRecorder(logURL: auditLogURL)
        self.sourceFileTrash = sourceFileTrash
        self.updateChecker = updateChecker
    }

    func commit(_ nextState: ModManagerState) -> ModManagerState {
        nextRevision &+= 1
        state = nextState
        state.revision = nextRevision
        stateStore.save(state)
        return state
    }

    func refreshedState(from state: ModManagerState) -> ModManagerState {
        var nextState = state
        nextState.hasSavedFolderAccess = folderAccessCoordinator.hasBookmark
        let install = install(for: nextState)

        if nextState.hasSavedFolderAccess {
            nextState.status = withFolderAccess(state: &nextState) {
                install.status()
            } ?? install.status()
        } else {
            nextState.status = install.status()
        }

        // The scan comes first because it undoes an interrupted move, which can
        // involve archived mods.
        reloadMods(in: &nextState)
        let isScanFailure = nextState.readiness.canManageMods && !nextState.hasLoadedMods
        let scanFailure = isScanFailure ? nextState.activityStatus : nil
        automaticallyPruneExpiredArchivedMods(in: &nextState)
        reloadArchivedMods(in: &nextState)
        reloadModSets(in: &nextState)
        reloadAuditTrail(in: &nextState)
        reloadSMAPILogReport(in: &nextState)
        // Without the mods nothing can be changed, so what else failed comes second.
        if let scanFailure {
            nextState.activityStatus = scanFailure
        }
        return nextState
    }

    func reconcileStartupModsFolderChange(
        from state: ModManagerState,
        previousModFolderTokens: Set<String>,
        appliedModSetID: String?
    ) -> ModManagerState {
        var refreshedState = refreshedState(from: state)
        let addedMods = addedMods(
            in: refreshedState,
            comparedTo: previousModFolderTokens
        )

        guard !addedMods.isEmpty else {
            return refreshedState
        }

        let selectedModSetID = refreshedState.selectedModSetID
        let appliedModSetID = appliedModSetID.flatMap { id in
            refreshedState.modSets.contains { $0.id == id } ? id : nil
        }

        if let appliedModSetID {
            setSelectedModSetID(appliedModSetID, in: &refreshedState)
            refreshedState.appliedModSetID = appliedModSetID
        }

        var reconciledState = reconcileAddedMods(
            addedMods,
            fallbackURLs: addedMods.map(\.url),
            source: .startupScan,
            shouldEnable: shouldEnableAddedMods(appliedModSetID: appliedModSetID),
            appliedModSetID: appliedModSetID,
            in: refreshedState
        )

        if reconciledState.modSets.contains(where: { $0.id == selectedModSetID }) {
            setSelectedModSetID(selectedModSetID, in: &reconciledState)
        }

        return reconciledState
    }

    func chooseModsFolder(_ selectedURL: URL, from state: ModManagerState) -> ModManagerState {
        var nextState = state
        let token = SecurityScopedAccessToken(url: selectedURL)
        defer {
            token.stop()
        }

        let resolvedURL = selectedURL.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedURL.lastPathComponent == StardewInstall.modFolderName else {
            recordFailure(AppStrings.Status.chooseFolderNamed(StardewInstall.modFolderName), in: &nextState)
            return nextState
        }
        // This can fail, so it comes before the search ends.
        let bookmark: Data
        do {
            bookmark = try folderAccessCoordinator.bookmark(for: resolvedURL)
        } catch {
            recordFailure(AppStrings.Status.couldNotSaveFolderAccess(error.localizedDescription), in: &nextState)
            return nextState
        }
        let copySession = bisectionSession(continuingInCopyAt: resolvedURL, in: nextState)
        guard endBisection(
            beforeChoosing: resolvedURL,
            continuesInCopy: copySession != nil,
            in: &nextState
        ) else {
            return nextState
        }

        folderAccessCoordinator.saveBookmark(bookmark)
        nextState.hasSavedFolderAccess = folderAccessCoordinator.hasBookmark
        nextState.modsDirectoryPath = resolvedURL.path
        nextState.bisectionSession = copySession ?? nextState.bisectionSession

        nextState = refreshedState(from: nextState)
        record(AppStrings.Status.selectedFolder(resolvedURL.path), in: &nextState)
        audit(
            .modsFolderSelected,
            summary: nextState.activityMessage,
            subjects: [auditSubjectForFolder(resolvedURL)],
            in: &nextState
        )
        return nextState
    }

    func createModFolder(from state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard nextState.hasSavedFolderAccess else {
            recordFailure(AppStrings.Status.chooseModsFolderBeforeCreating, in: &nextState)
            return nextState
        }

        do {
            let currentInstall = install(for: nextState)
            try performWithFolderAccess(state: &nextState) {
                try currentInstall.createModDirectory()
            }
            record(AppStrings.Status.createdModFolder(currentInstall.modDirectoryURL.path), in: &nextState)
            var refreshedState = refreshedState(from: nextState)
            audit(
                .modsFolderCreated,
                summary: refreshedState.activityMessage,
                subjects: [auditSubjectForFolder(currentInstall.modDirectoryURL)],
                in: &refreshedState
            )
            return refreshedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            recordFailure(AppStrings.Status.couldNotCreateModFolder(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func addMods(
        from selectedURLs: [URL],
        sourceCleanupSettings: SourceCleanupSettings,
        replacementPolicy: ModInstallReplacementPolicy = .newerOnly,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        nextState.pendingSourceCleanupOffer = nil
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        guard !selectedURLs.isEmpty else {
            recordFailure(AppStrings.Status.chooseModFoldersOrZipArchives, in: &nextState)
            return nextState
        }

        let sourceTokens = selectedURLs.map(SecurityScopedAccessToken.init(url:))
        defer {
            sourceTokens.forEach { $0.stop() }
        }

        do {
            let currentInstall = install(for: nextState)
            let addedModsShouldBeEnabled = shouldEnableAddedMods(in: nextState)
            let installResult = try performWithFolderAccess(state: &nextState) {
                try ModLibrary.installMods(
                    from: selectedURLs,
                    into: currentInstall,
                    enabled: addedModsShouldBeEnabled,
                    replacementPolicy: replacementPolicy,
                    archiveDirectory: currentInstall.archivedModsDirectoryURL
                )
            }
            return reconcileInstallResult(
                installResult,
                source: .selectedSources(selectedURLs),
                shouldEnable: addedModsShouldBeEnabled,
                sourceCleanupSettings: sourceCleanupSettings,
                in: nextState
            )
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            recordFailure(AppStrings.Status.couldNotAddMods(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func addPreviewedMods(
        _ preview: ModImportPreview,
        sourceCleanupSettings: SourceCleanupSettings,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        nextState.pendingSourceCleanupOffer = nil
        guard guardCanManageMods(in: &nextState) else {
            ModLibrary.discardImportPreview(preview)
            return nextState
        }

        guard preview.canInstall else {
            ModLibrary.discardImportPreview(preview)
            recordFailure(AppStrings.Status.noModFoldersInstalled, in: &nextState)
            return nextState
        }

        let accessURLs = preview.sourceURLs + preview.installableItems.map(\.sourceURL)
        let sourceTokens = accessURLs.map(SecurityScopedAccessToken.init(url:))
        defer {
            sourceTokens.forEach { $0.stop() }
            ModLibrary.discardImportPreview(preview)
        }

        do {
            let currentInstall = install(for: nextState)
            let addedModsShouldBeEnabled = shouldEnableAddedMods(in: nextState)
            let installResult = try performWithFolderAccess(state: &nextState) {
                try ModLibrary.installPreview(
                    preview,
                    into: currentInstall,
                    enabled: addedModsShouldBeEnabled,
                    archiveDirectory: currentInstall.archivedModsDirectoryURL
                )
            }
            return reconcileInstallResult(
                installResult,
                source: .selectedSources(preview.sourceURLs),
                shouldEnable: addedModsShouldBeEnabled,
                sourceCleanupSettings: sourceCleanupSettings,
                in: nextState
            )
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            recordFailure(AppStrings.Status.couldNotAddMods(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func setMod(_ mod: ModInfo, enabled: Bool, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        let previousState = nextState
        guard mod.isEnabled != enabled else {
            return nextState
        }

        do {
            let currentInstall = install(for: nextState)
            let destinationURL = try performWithFolderAccess(state: &nextState) {
                try ModLibrary.setEnabled(
                    mod,
                    enabled: enabled,
                    install: currentInstall
                )
            }
            let changeMessage = enabled
                ? AppStrings.Status.enabledMod(mod.displayName)
                : AppStrings.Status.disabledMod(mod.displayName)
            record(changeMessage, in: &nextState)
            nextState = refreshedState(from: nextState)
            var savedState = saveModChangesToSelectedModSet(
                since: previousState,
                in: nextState,
                isBackgroundWork: false,
                recordingSuccess: AppStrings.Status.updatedModSet(
                    after: changeMessage,
                    setName: nextState.modSetSelection.selectedSetName
                )
            )
            audit(
                enabled ? .modEnabled : .modDisabled,
                summary: savedState.activityMessage.isEmpty ? changeMessage : savedState.activityMessage,
                subjects: [auditSubjectForMod(mod, path: destinationURL.path)],
                in: &savedState
            )
            return savedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(AppStrings.Status.couldNotUpdateMod(mod.displayName, errorDescription: error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func setMods(
        _ mods: [ModInfo],
        enabled: Bool,
        in state: ModManagerState
    ) -> ModManagerState {
        guard !mods.isEmpty else {
            return state
        }

        guard mods.count > 1 else {
            return setMod(mods[0], enabled: enabled, in: state)
        }

        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        let previousState = nextState

        var changedMods: [(mod: ModInfo, destinationURL: URL)] = []
        var failedMods: [(mod: ModInfo, error: any Error)] = []
        do {
            let currentInstall = install(for: nextState)
            try performWithFolderAccess(state: &nextState) {
                for mod in mods where mod.isEnabled != enabled {
                    do {
                        changedMods.append(
                            (
                                mod,
                                try ModLibrary.setEnabled(
                                    mod,
                                    enabled: enabled,
                                    install: currentInstall
                                )
                            )
                        )
                    } catch {
                        failedMods.append((mod, error))
                    }
                }
            }
        } catch is SecurityScopedFolderAccessError {
            // The folder-access coordinator already recorded the problem.
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(
                AppStrings.Status.couldNotUpdateMod(
                    mods[0].displayName,
                    errorDescription: error.localizedDescription
                ),
                in: &nextState
            )
            return nextState
        }

        nextState = refreshedState(from: nextState)
        let failureMessage = failedMods.first.map { failure in
            AppStrings.Status.couldNotUpdateMod(
                failure.mod.displayName,
                errorDescription: failure.error.localizedDescription
            )
        }
        if let failureMessage {
            recordFailure(failureMessage, in: &nextState)
        }
        guard !changedMods.isEmpty else {
            return nextState
        }

        var changeMessage = enabled
            ? AppStrings.Status.enabledMods(count: changedMods.count)
            : AppStrings.Status.disabledMods(count: changedMods.count)
        if let failureMessage {
            changeMessage += " " + failureMessage
        }
        record(changeMessage, in: &nextState)
        var savedState = saveModChangesToSelectedModSet(
            since: previousState,
            in: nextState,
            isBackgroundWork: false,
            recordingSuccess: AppStrings.Status.updatedModSet(
                after: changeMessage,
                setName: nextState.modSetSelection.selectedSetName
            )
        )
        audit(
            enabled ? .modEnabled : .modDisabled,
            summary: savedState.activityMessage.isEmpty ? changeMessage : savedState.activityMessage,
            subjects: changedMods.map { auditSubjectForMod($0.mod, path: $0.destinationURL.path) },
            in: &savedState
        )
        return savedState
    }

    func deleteMod(_ mod: ModInfo, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        let previousState = nextState

        do {
            let currentInstall = install(for: nextState)
            let archivedURL = try performWithFolderAccess(state: &nextState) {
                try ModLibrary.archive(
                    mod,
                    into: currentInstall
                )
            }
            let changeMessage = AppStrings.Status.deletedModArchived(mod.displayName)
            record(changeMessage, in: &nextState)
            nextState = refreshedState(from: nextState)
            var savedState = saveModChangesToSelectedModSet(
                since: previousState,
                in: nextState,
                isBackgroundWork: false,
                recordingSuccess: AppStrings.Status.updatedModSet(
                    after: changeMessage,
                    setName: nextState.modSetSelection.selectedSetName
                )
            )
            audit(
                .modDeleted,
                summary: savedState.activityMessage.isEmpty ? changeMessage : savedState.activityMessage,
                subjects: [auditSubjectForMod(mod)],
                details: [
                    "archive_path": archivedURL.path,
                    "version": mod.manifest?.version?.trimmedNonEmpty ?? ""
                ],
                in: &savedState
            )
            return savedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(AppStrings.Status.couldNotDeleteMod(mod.displayName, errorDescription: error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func resolveDuplicateGroup(id: String, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        let previousState = nextState

        guard let group = nextState.duplicateGroups.first(where: { $0.id == id }),
              group.mods.count > 1,
              let keptMod = group.preferredCopy
        else {
            return nextState
        }

        let modsToArchive = group.mods.filter { $0.id != keptMod.id }
        do {
            let currentInstall = install(for: nextState)
            let (archivedURLs, playerFiles) = try performWithFolderAccess(state: &nextState) {
                // The newest copy can be one that was added beside the others and
                // has never been used. The settings are then in the copy that was.
                let playerFiles = try modsToArchive.copyInUse().map {
                    try ModLibrary.carryPlayerFiles(from: $0, to: keptMod)
                } ?? ModPlayerFiles.CarryResult()
                let archivedURLs = try ModLibrary.archiveCopies(
                    modsToArchive,
                    into: currentInstall
                )
                // The newest copy can be the one that is off. If another copy
                // was on, the mod was in use, so it stays on.
                if modsToArchive.contains(where: \.isEnabled) {
                    _ = try ModLibrary.setEnabled(
                        keptMod,
                        enabled: true,
                        install: currentInstall
                    )
                }
                return (archivedURLs, playerFiles)
            }
            var changeMessage = AppStrings.Status.keptAndArchivedDuplicates(
                keptName: keptMod.displayName,
                count: modsToArchive.count
            )
            let leftFilesBehind = playerFiles.failed || playerFiles.leftSettings
            if leftFilesBehind {
                changeMessage += " " + AppStrings.Status.playerFilesLeftBehind(keptMod.displayName)
            }
            record(changeMessage, in: &nextState)
            nextState = refreshedState(from: nextState)
            var savedState = saveModChangesToSelectedModSet(
                since: previousState,
                in: nextState,
                isBackgroundWork: false,
                recordingSuccess: AppStrings.Status.updatedModSet(
                    after: changeMessage,
                    setName: nextState.modSetSelection.selectedSetName
                )
            )
            let statusAfterSaving = savedState.activityStatus
            audit(
                .duplicatesResolved,
                summary: savedState.activityMessage.isEmpty ? changeMessage : savedState.activityMessage,
                subjects: modsToArchive.map { auditSubjectForMod($0) },
                details: [
                    "kept_folder": keptMod.folderName,
                    "kept_version": keptMod.manifest?.version?.trimmedNonEmpty ?? "",
                    "archive_paths": archivedURLs.map(\.path).joined(separator: "\n")
                ],
                in: &savedState
            )
            if leftFilesBehind {
                recordFailure(changeMessage, statusAfterSaving: statusAfterSaving, in: &savedState)
            }
            return savedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(
                AppStrings.Status.couldNotResolveDuplicates(error.localizedDescription),
                in: &nextState
            )
            return nextState
        }
    }

    func restoreArchivedMods(
        _ archivedMods: [ArchivedModInfo],
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        let previousState = nextState

        guard !archivedMods.isEmpty else {
            recordFailure(AppStrings.Status.chooseArchivedModsToRestore, in: &nextState)
            return nextState
        }

        do {
            let currentInstall = install(for: nextState)
            let restoreResults = try performWithFolderAccess(state: &nextState) {
                try ModLibrary.restoreArchivedMods(
                    archivedMods,
                    into: currentInstall,
                    archiveDirectory: currentInstall.archivedModsDirectoryURL
                )
            }
            let changeMessage = restoreSummary(for: restoreResults)
            record(changeMessage, in: &nextState)
            nextState = refreshedState(from: nextState)
            var savedState = saveModChangesToSelectedModSet(
                since: previousState,
                in: nextState,
                isBackgroundWork: false,
                recordingSuccess: AppStrings.Status.updatedModSet(
                    after: changeMessage,
                    setName: nextState.modSetSelection.selectedSetName
                )
            )
            audit(
                .modRestored,
                summary: savedState.activityMessage.isEmpty ? changeMessage : savedState.activityMessage,
                subjects: restoreResults.map(auditSubjectForRestoredMod),
                details: restoreDetails(for: restoreResults),
                in: &savedState
            )
            return savedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(AppStrings.Status.couldNotRestoreArchivedMods(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func deleteArchivedMods(
        _ archivedMods: [ArchivedModInfo],
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard !archivedMods.isEmpty else {
            recordFailure(AppStrings.Status.chooseArchivedModsToDelete, in: &nextState)
            return nextState
        }

        do {
            let currentInstall = install(for: nextState)
            let deletedCount = try ModLibrary.deleteArchivedMods(
                archivedMods,
                in: currentInstall
            )
            let message = AppStrings.Status.deletedArchivedMods(count: deletedCount)
            record(message, in: &nextState)
            nextState = refreshedState(from: nextState)
            auditArchivesPruned(
                count: deletedCount,
                summary: message,
                source: "permanent_delete",
                in: &nextState
            )
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(
                AppStrings.Status.couldNotDeleteArchivedMods(error.localizedDescription),
                in: &nextState
            )
            return nextState
        }
    }

    func pruneExpiredArchives(in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        do {
            let prunedCount = try pruneExpiredArchiveCount(in: nextState)
            record(AppStrings.Status.prunedExpiredArchives(count: prunedCount), in: &nextState)
            var refreshedState = refreshedState(from: nextState)
            auditArchivesPruned(
                count: prunedCount,
                summary: refreshedState.activityMessage,
                in: &refreshedState
            )
            return refreshedState
        } catch {
            nextState = refreshedState(from: nextState)
            recordFailure(AppStrings.Status.couldNotPruneArchivedMods(error.localizedDescription), in: &nextState)
            return nextState
        }
    }
}
