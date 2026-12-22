import Foundation

/// What a change to the Mods folder did, for the steps that follow it.
struct ModChange {
    var message: String
    /// A part of the change that failed, which the person is told about.
    var problem: String?
    var action: AuditLogAction
    var subjects: [AuditLogSubject]
    var details: [String: String] = [:]
    /// An update leaves every mod on or off as it was, so it has nothing to
    /// save.
    var savesToSelectedModSet = true
}

/// A mod that couldn't be turned on or off, and why.
struct ModSwitchError: LocalizedError {
    var mod: ModInfo
    var reason: any Error

    var errorDescription: String? {
        AppStrings.Status.couldNotUpdateMod(
            mod.displayName,
            errorDescription: reason.localizedDescription
        )
    }
}

extension ModManagerService {
    /// Changes the Mods folder, then takes the steps every such change needs:
    /// reads the folder again, saves what changed into the selected Mod Set, and
    /// adds an Activity entry. The folder is also read again after an error,
    /// because part of the change may have happened.
    ///
    /// `change` returns nil if there was nothing to change.
    func changeMods(
        in state: ModManagerState,
        _ change: (StardewInstall) throws -> ModChange?,
        recordingError recordError: (any Error, inout ModManagerState) -> Void
    ) -> ModManagerState {
        var nextState = state
        let currentInstall = install(for: state)
        let modChange: ModChange?
        do {
            modChange = try performWithFolderAccess(state: &nextState) {
                try change(currentInstall)
            }
        } catch is SecurityScopedFolderAccessError {
            // The folder-access coordinator already recorded the problem.
            return nextState
        } catch {
            nextState = refreshedState(from: nextState)
            recordError(error, &nextState)
            return nextState
        }

        nextState = refreshedState(from: nextState)
        guard let modChange else {
            return nextState
        }

        if let problem = modChange.problem {
            recordFailure(problem, in: &nextState)
        }
        record(modChange.message, in: &nextState)
        if modChange.savesToSelectedModSet {
            nextState = saveModChangesToSelectedModSet(
                since: state,
                after: modChange.message,
                in: nextState
            )
        }
        audit(
            modChange.action,
            summary: nextState.activityMessage,
            subjects: modChange.subjects,
            details: modChange.details,
            in: &nextState
        )
        return nextState
    }

    func setMod(_ mod: ModInfo, enabled: Bool, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState), mod.isEnabled != enabled else {
            return nextState
        }

        return changeMods(in: nextState) { install in
            let destinationURL = try ModLibrary.setEnabled(mod, enabled: enabled, install: install)
            return ModChange(
                message: enabled
                    ? AppStrings.Status.enabledMod(mod.displayName)
                    : AppStrings.Status.disabledMod(mod.displayName),
                action: enabled ? .modEnabled : .modDisabled,
                subjects: [auditSubjectForMod(mod, path: destinationURL.path)]
            )
        } recordingError: { error, state in
            recordFailure(
                AppStrings.Status.couldNotUpdateMod(
                    mod.displayName,
                    errorDescription: error.localizedDescription
                ),
                in: &state
            )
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

        return changeMods(in: nextState) { install in
            var changedSubjects: [AuditLogSubject] = []
            var firstFailure: ModSwitchError?
            for mod in mods where mod.isEnabled != enabled {
                do {
                    let destinationURL = try ModLibrary.setEnabled(
                        mod,
                        enabled: enabled,
                        install: install
                    )
                    changedSubjects.append(auditSubjectForMod(mod, path: destinationURL.path))
                } catch {
                    firstFailure = firstFailure ?? ModSwitchError(mod: mod, reason: error)
                }
            }
            guard !changedSubjects.isEmpty else {
                if let firstFailure {
                    throw firstFailure
                }
                return nil
            }

            let changeMessage = enabled
                ? AppStrings.Status.enabledMods(count: changedSubjects.count)
                : AppStrings.Status.disabledMods(count: changedSubjects.count)
            let failureMessage = firstFailure?.localizedDescription
            return ModChange(
                message: [changeMessage, failureMessage].compactMap { $0 }.joined(separator: " "),
                problem: failureMessage,
                action: enabled ? .modEnabled : .modDisabled,
                subjects: changedSubjects
            )
        } recordingError: { error, state in
            recordFailure(error.localizedDescription, in: &state)
        }
    }

    func deleteMod(_ mod: ModInfo, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        return changeMods(in: nextState) { install in
            let archivedURL = try ModLibrary.archive(mod, into: install)
            return ModChange(
                message: AppStrings.Status.deletedModArchived(mod.displayName),
                action: .modDeleted,
                subjects: [auditSubjectForMod(mod)],
                details: [
                    "archive_path": archivedURL.path,
                    "version": mod.manifest?.version?.trimmedNonEmpty ?? ""
                ]
            )
        } recordingError: { error, state in
            recordFailure(
                AppStrings.Status.couldNotDeleteMod(
                    mod.displayName,
                    errorDescription: error.localizedDescription
                ),
                in: &state
            )
        }
    }

    func resolveDuplicateGroup(id: String, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        guard let group = nextState.duplicateGroups.first(where: { $0.id == id }),
              group.mods.count > 1,
              let keptMod = group.preferredCopy
        else {
            return nextState
        }

        let modsToArchive = group.mods.filter { $0.id != keptMod.id }
        return changeMods(in: nextState) { install in
            // The newest copy can be one that was added beside the others and has
            // never been used. The settings are then in the copy that was.
            let carriedPlayerFiles = modsToArchive.copyInUse.map {
                ModLibrary.carryPlayerFiles(from: $0, to: keptMod)
            } ?? true
            let archivedURLs = try ModLibrary.archiveCopies(modsToArchive, into: install)
            // The newest copy can be the one that is off. If another copy was
            // on, the mod was in use, so it stays on.
            if modsToArchive.contains(where: \.isEnabled) {
                _ = try ModLibrary.setEnabled(keptMod, enabled: true, install: install)
            }
            return ModChange(
                message: AppStrings.Status.keptAndArchivedDuplicates(
                    keptName: keptMod.displayName,
                    count: modsToArchive.count
                ),
                problem: carriedPlayerFiles
                    ? nil
                    : AppStrings.Status.couldNotPreserveConfigs(keptMod.displayName),
                action: .duplicatesResolved,
                subjects: modsToArchive.map { auditSubjectForMod($0) },
                details: [
                    "kept_folder": keptMod.folderName,
                    "kept_version": keptMod.manifest?.version?.trimmedNonEmpty ?? "",
                    "archive_paths": archivedURLs.map(\.path).joined(separator: "\n")
                ]
            )
        } recordingError: { error, state in
            recordFailure(
                AppStrings.Status.couldNotResolveDuplicates(error.localizedDescription),
                in: &state
            )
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

        guard !archivedMods.isEmpty else {
            recordFailure(AppStrings.Status.chooseArchivedModsToRestore, in: &nextState)
            return nextState
        }

        return changeMods(in: nextState) { install in
            let restoreResults = try ModLibrary.restoreArchivedMods(
                archivedMods,
                into: install,
                archiveDirectory: install.archivedModsDirectoryURL
            )
            return ModChange(
                message: restoreSummary(for: restoreResults),
                action: .modRestored,
                subjects: restoreResults.map(auditSubjectForRestoredMod),
                details: restoreDetails(for: restoreResults)
            )
        } recordingError: { error, state in
            recordFailure(
                AppStrings.Status.couldNotRestoreArchivedMods(error.localizedDescription),
                in: &state
            )
        }
    }
}
