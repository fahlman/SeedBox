import Foundation

enum AddedModSource {
    case selectedSources([URL])
    case startupScan
    case watchedFolder

    var details: [String: String] {
        switch self {
        case .selectedSources(let urls):
            return [
                "source": "selected_sources",
                "source_paths": urls.map(\.path).joined(separator: "\n")
            ]
        case .startupScan:
            return [
                "source": "startup_scan"
            ]
        case .watchedFolder:
            return [
                "source": "watched_folder"
            ]
        }
    }
}

extension ModManagerService {
    /// What installing `installResult` did, for the steps after it.
    func modChange(
        for installResult: ModInstallResult,
        source: AddedModSource,
        shouldEnable: Bool,
        in state: ModManagerState
    ) -> ModChange {
        var details = installDetails(
            for: installResult,
            source: source,
            shouldEnable: shouldEnable
        )
        details["archive_retention_days"] = "\(state.archiveSettings.normalizedRetentionDays)"
        return ModChange(
            message: installSummary(for: installResult),
            action: auditAction(for: installResult),
            subjects: auditSubjects(for: installResult),
            details: details,
            savesToSelectedModSet: !installResult.installed.isEmpty
        )
    }

    /// Offers to clean up the files the mods came from, and tells the person
    /// about settings that couldn't be kept.
    func finishInstall(
        of installResult: ModInstallResult,
        sourceCleanupSettings: SourceCleanupSettings,
        in state: inout ModManagerState
    ) {
        let importSummary = installSummary(for: installResult)
        prepareSourceCleanupPresentation(
            for: installResult,
            importSummary: importSummary,
            settings: sourceCleanupSettings,
            in: &state
        )
        // An offer about the original files already shows this message.
        if installResult.updated.contains(where: \.settingsPreservationFailed),
           state.pendingSourceCleanupOffer == nil {
            recordFailure(importSummary, in: &state)
        }
    }

    func reconcileAddedMods(
        _ addedMods: [ModInfo],
        source: AddedModSource,
        shouldEnable: Bool,
        appliedModSetID: String? = nil,
        in state: ModManagerState
    ) -> ModManagerState {
        let decisions = addedMods.map { mod in
            (
                mod: mod,
                shouldEnable: shouldEnableAddedMod(
                    mod,
                    defaultShouldEnable: shouldEnable,
                    appliedModSetID: appliedModSetID ?? state.appliedModSetID,
                    in: state
                )
            )
        }

        // A mod that can't be changed, such as one that is locked in Finder,
        // stays as it is and doesn't hold up the others.
        var firstFailure: ModSwitchError?
        var nextState = changeMods(in: state) { install in
            var addedURLs: [URL] = []
            var installedStates: [Bool] = []
            for (mod, shouldEnable) in decisions {
                do {
                    addedURLs.append(
                        try ModLibrary.setEnabled(mod, enabled: shouldEnable, install: install)
                    )
                    installedStates.append(shouldEnable)
                } catch {
                    firstFailure = firstFailure ?? ModSwitchError(mod: mod, reason: error)
                    addedURLs.append(mod.url)
                    installedStates.append(mod.isEnabled)
                }
            }
            var details = source.details
            details["installed_state"] = installedStateDescription(for: installedStates)
            details["destination_paths"] = addedURLs.map(\.path).joined(separator: "\n")
            return ModChange(
                message: AppStrings.Status.addedModFolders(count: addedMods.count),
                action: .modsAdded,
                subjects: addedURLs.map(auditSubjectForInstalledMod),
                details: details
            )
        } recordingError: { error, state in
            recordBackgroundProblem(
                AppStrings.Status.couldNotReconcileAddedMods(error.localizedDescription),
                in: &state
            )
        }
        if let firstFailure {
            recordBackgroundProblem(
                AppStrings.Status.couldNotReconcileAddedMods(firstFailure.localizedDescription),
                in: &nextState
            )
        }
        return nextState
    }

    private func installedStateDescription(for decisions: [Bool]) -> String {
        if decisions.allSatisfy({ $0 }) {
            return "enabled"
        }
        if decisions.allSatisfy({ !$0 }) {
            return "disabled"
        }
        return "mixed"
    }

    func installSummary(for installResult: ModInstallResult) -> String {
        let failedConfigNames = installResult.updated
            .filter(\.settingsPreservationFailed)
            .map(\.displayName)
        guard !failedConfigNames.isEmpty else {
            return installCountSummary(for: installResult)
        }

        return installCountSummary(for: installResult) + " "
            + AppStrings.Status.couldNotPreserveConfigs(failedConfigNames.joined(separator: ", "))
    }

    private func installCountSummary(for installResult: ModInstallResult) -> String {
        if installResult.installed.isEmpty,
           installResult.updated.isEmpty,
           installResult.skipped.count == 1,
           let skipped = installResult.skipped.first {
            switch skipped.reason {
            case .alreadyInstalled:
                return AppStrings.Status.alreadyInstalledMod(skipped.displayName)
            case .duplicateInSelection:
                return AppStrings.Status.duplicatedSelectedMod(skipped.displayName)
            }
        }

        if installResult.installed.isEmpty,
           installResult.updated.count == 1,
           installResult.skipped.isEmpty,
           let updated = installResult.updated.first {
            return AppStrings.Status.replacedMod(
                updated.displayName,
                previousVersion: updated.previousVersion,
                installedVersion: updated.installedVersion,
                replacementKind: updated.replacementKind
            )
        }

        var sentences: [String] = []
        if !installResult.installed.isEmpty {
            sentences.append(AppStrings.Status.addedModFoldersSentence(count: installResult.installed.count))
        }
        if !installResult.updated.isEmpty {
            sentences.append(AppStrings.Status.updatedModFolders(count: installResult.updated.count))
        }
        if !installResult.skipped.isEmpty {
            let alreadyInstalledCount = installResult.skipped.filter { $0.reason == .alreadyInstalled }.count
            let duplicateSelectionCount = installResult.skipped.count - alreadyInstalledCount

            if alreadyInstalledCount > 0 {
                sentences.append(AppStrings.Status.skippedAlreadyInstalledMods(count: alreadyInstalledCount))
            }
            if duplicateSelectionCount > 0 {
                sentences.append(AppStrings.Status.skippedDuplicatedSelectedMods(count: duplicateSelectionCount))
            }
        }

        guard !sentences.isEmpty else {
            return AppStrings.Status.noModFoldersInstalled
        }

        return sentences.joined(separator: " ")
    }

    func auditAction(for installResult: ModInstallResult) -> AuditLogAction {
        if !installResult.installed.isEmpty {
            return .modsAdded
        }

        if !installResult.updated.isEmpty {
            return .modsUpdated
        }

        return .modsInstallSkipped
    }

    func auditSubjects(for installResult: ModInstallResult) -> [AuditLogSubject] {
        let installedSubjects = installResult.installed.map { install in
            AuditLogSubject(
                kind: .mod,
                id: nil,
                name: install.displayName,
                path: install.destinationURL.path
            )
        }
        let updatedSubjects = installResult.updated.map { update in
            AuditLogSubject(
                kind: .mod,
                id: nil,
                name: update.displayName,
                path: update.destinationURL.path
            )
        }
        let skippedSubjects = installResult.skipped.map { skipped in
            AuditLogSubject(
                kind: .mod,
                id: nil,
                name: skipped.displayName,
                path: skipped.existingURL?.path ?? skipped.sourceURL.path
            )
        }

        return installedSubjects + updatedSubjects + skippedSubjects
    }

    func installDetails(
        for installResult: ModInstallResult,
        source: AddedModSource,
        shouldEnable: Bool
    ) -> [String: String] {
        var details = source.details
        details["installed_state"] = shouldEnable ? "enabled" : "disabled"
        details["added_count"] = "\(installResult.installed.count)"
        details["updated_count"] = "\(installResult.updated.count)"
        details["skipped_count"] = "\(installResult.skipped.count)"
        details["destination_paths"] = installResult.installedURLs.map(\.path).joined(separator: "\n")
        details["archive_paths"] = installResult.updated.map(\.archivedURL.path).joined(separator: "\n")
        details["skipped_mods"] = installResult.skipped.map { skipped in
            "\(skipped.displayName): \(skipped.reason.auditText)"
        }
        .joined(separator: "\n")
        details["version_changes"] = installResult.updated.map { update in
            "\(update.displayName): \(update.previousVersion ?? "unknown") -> \(update.installedVersion ?? "unknown")"
        }
        .joined(separator: "\n")
        details["preserved_configs"] = installResult.updated
            .filter(\.preservedConfig)
            .map(\.displayName)
            .joined(separator: "\n")
        details["config_failures"] = installResult.updated
            .filter(\.settingsPreservationFailed)
            .map(\.displayName)
            .joined(separator: "\n")
        return details
    }

    func addedMods(
        in currentState: ModManagerState,
        comparedTo previousState: ModManagerState
    ) -> [ModInfo] {
        let previousTokens = Set(previousState.mods.map { $0.enabledFolderName.normalizedFolderToken })
        return addedMods(in: currentState, comparedTo: previousTokens)
    }

    func addedMods(
        in currentState: ModManagerState,
        comparedTo previousTokens: Set<String>
    ) -> [ModInfo] {
        currentState.mods.filter { mod in
            !previousTokens.contains(mod.enabledFolderName.normalizedFolderToken)
        }
    }
}

private extension SkippedModInstallReason {
    var auditText: String {
        switch self {
        case .alreadyInstalled:
            return "already_installed"
        case .duplicateInSelection:
            return "duplicate_in_selection"
        }
    }
}
