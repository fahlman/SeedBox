import Foundation

extension ModManagerService {
    /// Saves what changed about the installed mods since `previousState` into the
    /// selected set. Only those changes are saved, never the whole Mods folder:
    /// the selected set may not be the one that is applied, and a mod can be
    /// missing for a while.
    func saveModChangesToSelectedModSet(
        since previousState: ModManagerState,
        after changeMessage: String,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard let selectedSet = nextState.modSetSelection.selectedSet else {
            nextState.appliedModSetID = nil
            return nextState
        }
        guard selectedSet.isUserEditable else {
            if ModSetResolver.matches(selectedSet, mods: nextState.mods, in: nextState.modSets) {
                nextState.appliedModSetID = selectedSet.id
            } else if nextState.appliedModSetID == selectedSet.id {
                nextState.appliedModSetID = nil
            }
            return nextState
        }
        do {
            try ModSetStore.saveSet(
                ModSetResolver.recordingChanges(
                    from: previousState.mods,
                    to: nextState.mods,
                    in: selectedSet,
                    allSets: nextState.modSets
                ),
                install: install(for: nextState)
            )
            nextState.appliedModSetID = selectedSet.id
            record(
                AppStrings.Status.updatedModSet(after: changeMessage, setName: selectedSet.name),
                in: &nextState
            )
            return refreshedState(from: nextState)
        } catch {
            recordFailure(AppStrings.Status.couldNotSaveModSet(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func applyModSet(
        _ set: ModSet,
        in currentState: ModManagerState,
        state: inout ModManagerState
    ) throws -> Int {
        try performWithFolderAccess(state: &state) {
            try ModSetStore.applySet(
                set,
                in: currentState.modSets,
                install: install(for: currentState)
            )
        }
    }

    func modSetApplyAuditDetails(
        changedCount: Int,
        resolved: ResolvedModSet,
        in state: ModManagerState
    ) -> [String: String] {
        var details = ["changed_count": "\(changedCount)"]
        guard let parentID = resolved.set.parentID else {
            return details
        }

        details["inherits_from_id"] = parentID
        details["inherits_from_name"] = state.modSets
            .first { $0.id == parentID }?
            .name ?? parentID
        if !resolved.appliedAncestorIDs.isEmpty {
            details["inheritance_chain"] = resolved.appliedAncestorIDs.joined(separator: " > ")
        }
        if resolved.hasInheritanceCycle {
            details["inheritance_warning"] = "cycle_broken"
        } else if resolved.hasMissingParent {
            details["inheritance_warning"] = "missing_parent"
        }
        return details
    }

    func createModSet(
        named name: String,
        from sourceSet: ModSet? = nil,
        parentID: String? = nil,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        let source = sourceSet ?? ModSetStore.snapshotSet(
            id: "current",
            name: AppStrings.ModSetNames.current,
            from: nextState.mods
        )

        // Only honor a base that still exists; an unknown id is ignored so the
        // new set is simply standalone.
        let resolvedParentID = parentID.flatMap { id in
            nextState.modSets.contains { $0.id == id } ? id : nil
        }

        do {
            // The chosen base can differ from the source's, and the new set
            // keeps the source's mods on and off either way.
            let newSet = try ModSetStore.createSet(
                named: name,
                from: ModSetResolver.changingBase(
                    of: source,
                    to: resolvedParentID,
                    installedFolderNames: nextState.mods.map(\.enabledFolderName),
                    in: nextState.modSets
                ),
                existingSets: nextState.modSets
            )

            try ModSetStore.saveSet(
                newSet,
                install: install(for: nextState)
            )

            let createdSetMatchesCurrentMods = sourceSet == nil
                || nextState.appliedModSetID == sourceSet?.id
            setSelectedModSetID(newSet.id, in: &nextState)
            nextState.appliedModSetID = createdSetMatchesCurrentMods ? newSet.id : nil
            record(AppStrings.Status.createdModSet(newSet.name), in: &nextState)
            var refreshedState = refreshedState(from: nextState)
            audit(
                .modSetCreated,
                summary: refreshedState.activityMessage,
                subjects: [auditSubjectForModSet(newSet)],
                details: [
                    "source_mod_set_id": sourceSet?.id ?? "current",
                    "source_mod_set_name": sourceSet?.name ?? AppStrings.ModSetNames.current
                ],
                in: &refreshedState
            )
            return refreshedState
        } catch {
            recordFailure(AppStrings.Status.couldNotCreateModSet(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    func duplicateSelectedModSet(
        named name: String,
        parentID: String? = nil,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState),
              let selectedSet = nextState.modSetSelection.selectedSet
        else {
            return nextState
        }

        return createModSet(named: name, from: selectedSet, parentID: parentID, in: nextState)
    }

    /// Changes a Mod Set's name, its base, or both in one save. No mod folder
    /// changes: a new base keeps every installed mod on or off as it is.
    func updateModSet(
        id: ModSet.ID,
        to details: ModSetDetails,
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        guard
            let currentSet = nextState.modSets.first(where: { $0.id == id }),
            currentSet.isUserEditable
        else {
            return nextState
        }

        let trimmedName = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            recordFailure(AppStrings.Status.setNameCannotBeEmpty, in: &nextState)
            return nextState
        }

        let changesName = trimmedName != currentSet.name
        let changesBase = details.parentID != currentSet.parentID
        guard changesName || changesBase else {
            return nextState
        }

        let otherSets = nextState.modSets.filter { $0.id != currentSet.id }
        if ModSetStore.hasSet(named: trimmedName, in: otherSets) {
            recordFailure(AppStrings.Errors.duplicateModSetName(trimmedName), in: &nextState)
            return nextState
        }

        var newBase: ModSet?
        if changesBase, let parentID = details.parentID {
            newBase = ModSetResolver
                .availableBaseSets(for: currentSet.id, in: nextState.modSets)
                .first { $0.id == parentID }
            guard newBase != nil else {
                recordFailure(
                    AppStrings.Errors.baseSetUnavailable(for: currentSet.name),
                    in: &nextState
                )
                return nextState
            }
        }

        var updatedSet = currentSet
        if changesBase {
            updatedSet = ModSetResolver.changingBase(
                of: currentSet,
                to: details.parentID,
                installedFolderNames: nextState.mods.map(\.enabledFolderName),
                in: nextState.modSets
            )
        }
        updatedSet.name = trimmedName

        do {
            try ModSetStore.saveSet(
                updatedSet,
                install: install(for: nextState)
            )
        } catch {
            recordFailure(AppStrings.Status.couldNotSaveModSet(error.localizedDescription), in: &nextState)
            return nextState
        }

        let renamedMessage = AppStrings.Status.renamedSet(to: trimmedName)
        let changedBaseMessage = newBase.map {
            AppStrings.Status.changedBaseSet(of: trimmedName, to: $0.name)
        } ?? AppStrings.Status.removedBaseSet(from: trimmedName)
        record(changesBase ? changedBaseMessage : renamedMessage, in: &nextState)

        var refreshedState = refreshedState(from: nextState)
        if changesName {
            audit(
                .modSetRenamed,
                summary: renamedMessage,
                subjects: [auditSubjectForModSet(updatedSet)],
                details: [
                    "old_name": currentSet.name,
                    "new_name": trimmedName
                ],
                in: &refreshedState
            )
        }
        if changesBase {
            audit(
                .modSetBaseChanged,
                summary: changedBaseMessage,
                subjects: [auditSubjectForModSet(updatedSet)],
                details: [
                    "old_base_set_id": currentSet.parentID,
                    "new_base_set_id": updatedSet.parentID
                ].compactMapValues { $0 },
                in: &refreshedState
            )
        }
        return refreshedState
    }

    /// Checks a `.seedboxset` file and, if it is valid, asks whether to import
    /// it. Nothing is added yet.
    func reviewModSetImport(fromFileAt url: URL, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        do {
            let document = try ModSetTransfer.readDocument(fromFileAt: url)
            nextState.pendingModSetImports.append(PendingModSetImport(document: document))
        } catch {
            recordFailure(
                AppStrings.Status.couldNotImportModSet(error.localizedDescription),
                in: &nextState
            )
        }
        return nextState
    }

    /// Adds a reviewed Mod Set under a fresh id and non-colliding name. The
    /// imported set is selected but not applied, so nothing changes in the Mods
    /// folder until the user chooses to apply it.
    func importModSet(from document: SeedBoxSetDocument, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        do {
            let importedSet = SeedBoxSetCodec.importedModSet(
                from: document,
                existingSets: nextState.modSets
            )
            try ModSetStore.saveSet(importedSet, install: install(for: nextState))
            setSelectedModSetID(importedSet.id, in: &nextState)
            nextState.appliedModSetID = nil
            record(AppStrings.Status.importedModSet(importedSet.name), in: &nextState)
            var refreshed = refreshedState(from: nextState)
            audit(
                .modSetImported,
                summary: refreshed.activityMessage,
                subjects: [auditSubjectForModSet(importedSet)],
                in: &refreshed
            )
            return refreshed
        } catch {
            recordFailure(
                AppStrings.Status.couldNotImportModSet(error.localizedDescription),
                in: &nextState
            )
            return nextState
        }
    }

    /// Restores a previously deleted (or duplicated-then-undone) Mod Set from
    /// its exact stored definition, keeping its id so inheritance references and
    /// selection stay valid. Used by undo; it rewrites definitions only and does
    /// not change mod folders.
    ///
    /// `dependents` are the sets that used it as their base when it was deleted;
    /// they use it again.
    func restoreModSet(
        _ set: ModSet,
        dependents: [ModSet],
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        do {
            try ModSetStore.saveSet(set, install: install(for: nextState))
            let restoredDependents = ModSetResolver.movingDependents(
                dependents,
                backTo: set,
                installedFolderNames: nextState.mods.map(\.enabledFolderName),
                in: nextState.modSets.filter { $0.id != set.id } + [set]
            )
            for dependent in restoredDependents {
                try ModSetStore.saveSet(dependent, install: install(for: nextState))
            }
            var refreshed = refreshedState(from: nextState)
            if refreshed.modSets.contains(where: { $0.id == set.id }) {
                setSelectedModSetID(set.id, in: &refreshed)
            }
            record(AppStrings.Status.createdModSet(set.name), in: &refreshed)
            return refreshed
        } catch {
            recordFailure(
                AppStrings.Status.couldNotCreateModSet(error.localizedDescription),
                in: &nextState
            )
            return nextState
        }
    }

    func selectModSet(id: String, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        let isReapplyingSelectedSet = nextState.selectedModSetID == id
        guard !isReapplyingSelectedSet || nextState.appliedModSetID != id else {
            return nextState
        }

        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }

        guard let setToApply = nextState.modSets.first(where: { $0.id == id }) else {
            recordFailure(AppStrings.Status.couldNotApplySetSelectionMissing, in: &nextState)
            return nextState
        }

        do {
            let resolved = ModSetResolver.resolve(setToApply, in: nextState.modSets)
            let changedCount = try applyModSet(setToApply, in: nextState, state: &nextState)
            setSelectedModSetID(id, in: &nextState)
            nextState.appliedModSetID = id
            record(AppStrings.Status.appliedSet(setToApply.name, changedCount: changedCount), in: &nextState)
            var refreshedState = refreshedState(from: nextState)
            audit(
                .modSetApplied,
                summary: refreshedState.activityMessage,
                subjects: [auditSubjectForModSet(setToApply)],
                details: modSetApplyAuditDetails(changedCount: changedCount, resolved: resolved, in: nextState),
                in: &refreshedState
            )
            return refreshedState
        } catch is SecurityScopedFolderAccessError {
            return nextState
        } catch {
            recordFailure(AppStrings.Status.couldNotApplySet(error.localizedDescription), in: &nextState)
            return nextState
        }
    }

    /// Deletes a Mod Set. Sets that use it as their base keep the same mods on
    /// and off.
    func deleteModSet(_ set: ModSet, in state: ModManagerState) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return nextState
        }
        guard set.isUserDeletable else {
            return nextState
        }

        let dependents = ModSetResolver.sets(
            directlyInheritingFrom: set.id,
            in: nextState.modSets
        )
        let movedDependents = ModSetResolver.movingDependents(
            off: set,
            installedFolderNames: nextState.mods.map(\.enabledFolderName),
            in: nextState.modSets
        )
        do {
            // Before the deletion, so no set is ever left with a missing base.
            for dependent in movedDependents {
                try ModSetStore.saveSet(dependent, install: install(for: nextState))
            }
            try ModSetStore.deleteSet(
                set,
                install: install(for: nextState)
            )
        } catch {
            // The base is still there. Sets that can't be put back on it keep
            // the same mods on and off either way.
            for dependent in dependents {
                try? ModSetStore.saveSet(dependent, install: install(for: nextState))
            }
            recordFailure(AppStrings.Status.couldNotDeleteModSet(error.localizedDescription), in: &nextState)
            return nextState
        }

        let auditDetails: [String: String] = movedDependents.isEmpty
            ? [:]
            : ["dependent_set_ids": movedDependents.map(\.id).joined(separator: "\n")]

        guard nextState.selectedModSetID == set.id else {
            if nextState.appliedModSetID == set.id {
                nextState.appliedModSetID = nil
            }

            record(AppStrings.Status.deletedModSet(set.name), in: &nextState)
            var refreshedState = refreshedState(from: nextState)
            auditDeletedModSet(set, wasSelected: false, details: auditDetails, in: &refreshedState)
            return refreshedState
        }

        let fallbackSet = nextState.modSets.first { $0.id != set.id }
        setSelectedModSetID(fallbackSet?.id ?? ModSetStore.defaultSetID, in: &nextState)
        nextState.appliedModSetID = nil
        record(AppStrings.Status.deletedModSet(set.name), in: &nextState)
        var refreshedState = refreshedState(from: nextState)
        auditDeletedModSet(set, wasSelected: true, details: auditDetails, in: &refreshedState)
        return refreshedState
    }
}
