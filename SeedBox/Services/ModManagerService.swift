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
        let copySession = bisectionSession(continuingInCopyAt: resolvedURL, in: nextState)
        guard endBisection(
            beforeChoosing: resolvedURL,
            continuesInCopy: copySession != nil,
            in: &nextState
        ) else {
            return nextState
        }

        do {
            try folderAccessCoordinator.saveBookmark(for: resolvedURL)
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
        } catch {
            recordFailure(AppStrings.Status.couldNotSaveFolderAccess(error.localizedDescription), in: &nextState)
            return nextState
        }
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

        let shouldEnable = shouldEnableAddedMods(in: nextState)
        var installResult: ModInstallResult?
        nextState = changeMods(in: nextState) { install in
            let result = try ModLibrary.installPreview(
                preview,
                into: install,
                enabled: shouldEnable,
                archiveDirectory: install.archivedModsDirectoryURL
            )
            installResult = result
            return modChange(
                for: result,
                source: .selectedSources(preview.sourceURLs),
                shouldEnable: shouldEnable,
                in: state
            )
        } recordingError: { error, state in
            recordFailure(
                AppStrings.Status.couldNotAddMods(error.localizedDescription),
                in: &state
            )
        }
        if let installResult {
            finishInstall(
                of: installResult,
                sourceCleanupSettings: sourceCleanupSettings,
                in: &nextState
            )
        }
        return nextState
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
