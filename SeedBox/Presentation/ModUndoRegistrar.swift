import Foundation

/// Registers undoable mod operations with a native `UndoManager`.
///
/// Undo and redo are wired through the system `UndoManager` (so the Edit menu
/// items and ⌘Z / ⇧⌘Z work automatically) rather than a parallel history.
/// Because the underlying mod operations are async and file-backed, each undo
/// re-registers its redo synchronously — while the manager is still undoing, so
/// it lands on the redo stack — and only performs the inverse when the mod is
/// still in the state the original action left it in. That guard keeps undo
/// from silently clobbering a newer change the user made in between.
@MainActor
enum ModUndoRegistrar {
    static func registerModToggle(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        modID: String,
        restoringTo previousEnabled: Bool,
        appliedValue: Bool
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            let stillMatches = viewModel.state.mods.first(where: {
                $0.id == modID
            })?.isEnabled == appliedValue
            guard viewModel.hasPendingUndoOperation || stillMatches else {
                // The mod changed since the action; skip rather than
                // overwrite the newer state. No redo is registered.
                return
            }

            // Register the redo now, while still undoing, so it is filed on
            // the redo stack with the values swapped.
            registerModToggle(
                in: undoManager,
                viewModel: viewModel,
                modID: modID,
                restoringTo: appliedValue,
                appliedValue: previousEnabled
            )

            viewModel.enqueueUndoOperation {
                await viewModel.setMod(
                    id: modID,
                    enabled: previousEnabled,
                    ifCurrently: appliedValue
                )
            }
        }

        undoManager.setActionName(
            appliedValue ? AppStrings.Undo.enableMod : AppStrings.Undo.disableMod
        )
    }

    static func registerModToggles(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        changes: [ModEnabledStateMutation]
    ) {
        guard let firstChange = changes.first,
              changes.allSatisfy({
                  $0.previousEnabled == firstChange.previousEnabled
                      && $0.appliedEnabled == firstChange.appliedEnabled
              })
        else {
            return
        }

        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            let stillMatches = changes.allSatisfy { change in
                viewModel.state.mods.first(where: { $0.id == change.modID })?
                    .isEnabled == change.appliedEnabled
            }
            guard viewModel.hasPendingUndoOperation || stillMatches else {
                return
            }

            registerModToggles(
                in: undoManager,
                viewModel: viewModel,
                changes: changes.map {
                    ModEnabledStateMutation(
                        modID: $0.modID,
                        previousEnabled: $0.appliedEnabled,
                        appliedEnabled: $0.previousEnabled
                    )
                }
            )

            let expectedStates = Dictionary(
                uniqueKeysWithValues: changes.map {
                    ($0.modID, $0.appliedEnabled)
                }
            )
            viewModel.enqueueUndoOperation {
                let appliedChanges = await viewModel.setMods(
                    ids: changes.map(\.modID),
                    enabled: firstChange.previousEnabled,
                    ifCurrently: expectedStates
                )
                return appliedChanges.count == changes.count
            }
        }

        let actionName: String
        if changes.count == 1 {
            actionName = firstChange.appliedEnabled
                ? AppStrings.Undo.enableMod
                : AppStrings.Undo.disableMod
        } else {
            actionName = firstChange.appliedEnabled
                ? AppStrings.Undo.enableMods
                : AppStrings.Undo.disableMods
        }
        undoManager.setActionName(actionName)
    }

    /// Registers undo for applying a Mod Set. Undo re-applies the previously
    /// selected set, and only when the set this action applied is still the
    /// selected one, so a later selection is not silently reverted.
    static func registerModSetApply(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        previousSetID: String,
        appliedSetID: String
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            guard viewModel.hasPendingUndoOperation
                || viewModel.state.selectedModSetID == appliedSetID
            else {
                return
            }

            registerModSetApply(
                in: undoManager,
                viewModel: viewModel,
                previousSetID: appliedSetID,
                appliedSetID: previousSetID
            )

            viewModel.enqueueUndoOperation {
                await viewModel.selectModSet(
                    id: previousSetID,
                    ifCurrentlySelected: appliedSetID
                )
            }
        }

        undoManager.setActionName(AppStrings.Undo.applyModSet)
    }

    /// Registers undo for editing a Mod Set's name, its base, or both. Undo
    /// resolves the set by its stable identifier and only runs while the set
    /// still carries the name and base the original action gave it.
    static func registerModSetEdit(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        setID: String,
        previousDetails: ModSetDetails,
        newDetails: ModSetDetails
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            let stillMatches = viewModel.state.modSets.first(where: {
                $0.id == setID
            })?.details == newDetails
            guard viewModel.hasPendingUndoOperation || stillMatches else {
                return
            }

            registerModSetEdit(
                in: undoManager,
                viewModel: viewModel,
                setID: setID,
                previousDetails: newDetails,
                newDetails: previousDetails
            )

            viewModel.enqueueUndoOperation {
                await viewModel.updateModSet(
                    id: setID,
                    to: previousDetails,
                    ifCurrently: newDetails
                )
            }
        }

        undoManager.setActionName(
            previousDetails.parentID == newDetails.parentID
                ? AppStrings.Undo.renameModSet
                : AppStrings.Undo.editModSet
        )
    }

    /// Whether a just-deleted mod can still be restored (its deleted archive is
    /// present), used to decide whether to register the undo at all.
    static func canUndoDeletion(of folderName: String, in state: ModManagerState) -> Bool {
        mostRecentDeletedArchive(for: folderName, in: state) != nil
    }

    /// Whether a just-restored mod can be re-archived (it is currently
    /// installed), used to decide whether to register the undo.
    static func canUndoRestoration(of folderName: String, in state: ModManagerState) -> Bool {
        let token = folderName.normalizedFolderToken
        return state.mods.contains { $0.enabledFolderName.normalizedFolderToken == token }
    }

    /// Registers undo for deleting (archiving) a mod. Undo restores the mod's
    /// most recent deleted archive; redo deletes it again. Each direction looks
    /// up the current archive/mod by folder name and skips if it is gone, so a
    /// later manual change is not clobbered. `actionName` names the originating
    /// action and is preserved across the undo/redo cycle.
    static func registerModDeletion(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        folderName: String,
        actionName: String = AppStrings.Undo.deleteMod
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            guard viewModel.hasPendingUndoOperation
                || canUndoDeletion(of: folderName, in: viewModel.state)
            else {
                return
            }
            registerModRestoration(
                in: undoManager,
                viewModel: viewModel,
                folderName: folderName,
                actionName: actionName
            )
            viewModel.enqueueUndoOperation {
                await viewModel.restoreMostRecentDeletedMod(
                    folderName: folderName
                )
            }
        }
        undoManager.setActionName(actionName)
    }

    /// Registers undo for restoring an archived mod. Undo deletes (re-archives)
    /// it; redo restores it. Used both as the inverse step of a deletion and as
    /// the entry point when the user restores from Restore History.
    static func registerModRestoration(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        folderName: String,
        actionName: String = AppStrings.Undo.restoreMod
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            guard viewModel.hasPendingUndoOperation
                || canUndoRestoration(of: folderName, in: viewModel.state)
            else {
                return
            }
            registerModDeletion(
                in: undoManager,
                viewModel: viewModel,
                folderName: folderName,
                actionName: actionName
            )
            viewModel.enqueueUndoOperation {
                await viewModel.deleteInstalledMod(folderName: folderName)
            }
        }
        undoManager.setActionName(actionName)
    }

    private static func mostRecentDeletedArchive(
        for folderName: String,
        in state: ModManagerState
    ) -> ArchivedModInfo? {
        let token = folderName.normalizedFolderToken
        return state.archivedMods
            .filter { $0.reason == .deleted && $0.enabledFolderName.normalizedFolderToken == token }
            .max { ($0.archivedDate ?? .distantPast) < ($1.archivedDate ?? .distantPast) }
    }

    /// Registers undo for an action that created or removed a Mod Set.
    ///
    /// `deleted` describes the state the action produced: `true` when the set
    /// was deleted (undo restores it), `false` when it was created/duplicated
    /// (undo deletes it). The undo runs only when the set's presence still
    /// matches what the action produced, so a later change is not clobbered.
    ///
    /// `dependents` are the sets that used the set as their base before it was
    /// deleted. Restoring it makes them use it again.
    static func registerModSetExistence(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        set: ModSet,
        dependents: [ModSet] = [],
        deleted: Bool,
        actionName: String
    ) {
        registerModSetExistence(
            in: undoManager,
            viewModel: viewModel,
            snapshot: ModSetSnapshot(set: set, dependents: dependents),
            deleted: deleted,
            actionName: actionName
        )
    }

    /// A Mod Set as it was when it was last removed, and the sets that used it as
    /// their base. The removal fills it in, because earlier Undo steps can still
    /// be waiting when the next one is registered.
    @MainActor
    private final class ModSetSnapshot {
        var set: ModSet
        var dependents: [ModSet]

        init(set: ModSet, dependents: [ModSet]) {
            self.set = set
            self.dependents = dependents
        }
    }

    private static func registerModSetExistence(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        snapshot: ModSetSnapshot,
        deleted: Bool,
        actionName: String
    ) {
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            let id = snapshot.set.id
            let exists = viewModel.state.modSets.contains { $0.id == id }
            guard viewModel.hasPendingUndoOperation || exists == !deleted else {
                return
            }

            registerModSetExistence(
                in: undoManager,
                viewModel: viewModel,
                snapshot: snapshot,
                deleted: !deleted,
                actionName: actionName
            )

            if deleted {
                viewModel.enqueueUndoOperation {
                    await viewModel.restoreModSet(snapshot.set, dependents: snapshot.dependents)
                }
            } else {
                viewModel.enqueueUndoOperation {
                    let modSets = viewModel.state.modSets
                    if let currentSet = modSets.first(where: { $0.id == id }) {
                        snapshot.set = currentSet
                        snapshot.dependents = ModSetResolver.sets(directlyInheritingFrom: id, in: modSets)
                    }
                    return await viewModel.deleteModSet(snapshot.set)
                }
            }
        }

        undoManager.setActionName(actionName)
    }
}
