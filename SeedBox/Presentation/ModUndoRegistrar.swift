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
///
/// Each one also belongs to the Mods folder its action ran in. Another folder can
/// hold the same mod in the same state, and an undo never changes that one.
@MainActor
enum ModUndoRegistrar {
    static func registerModToggle(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        modID: String,
        restoringTo previousEnabled: Bool,
        appliedValue: Bool
    ) {
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                let stillMatches = viewModel.state.mods.first(where: {
                    $0.id == modID
                })?.isEnabled == appliedValue
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation || stillMatches
                else {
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

                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    service.setModResult(
                        id: modID,
                        enabled: previousEnabled,
                        expectedEnabled: appliedValue
                    )
                }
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

        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                let stillMatches = changes.allSatisfy { change in
                    viewModel.state.mods.first(where: { $0.id == change.modID })?
                        .isEnabled == change.appliedEnabled
                }
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation || stillMatches
                else {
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
                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    let result = service.setModsResult(
                        ids: changes.map(\.modID),
                        enabled: firstChange.previousEnabled,
                        expectedStates: expectedStates
                    )
                    return ModManagerServiceResult(
                        state: result.state,
                        value: result.value.count == changes.count
                    )
                }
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
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation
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

                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    service.selectModSetResult(
                        id: previousSetID,
                        expectedSelectedSetID: appliedSetID
                    )
                }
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
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                let stillMatches = viewModel.state.modSets.first(where: {
                    $0.id == setID
                })?.details == newDetails
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation || stillMatches
                else {
                    return
                }

                registerModSetEdit(
                    in: undoManager,
                    viewModel: viewModel,
                    setID: setID,
                    previousDetails: newDetails,
                    newDetails: previousDetails
                )

                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    service.updateModSetResult(
                        id: setID,
                        to: previousDetails,
                        expectedDetails: newDetails
                    )
                }
            }
        }

        undoManager.setActionName(
            previousDetails.parentID == newDetails.parentID
                ? AppStrings.Undo.renameModSet
                : AppStrings.Undo.editModSet
        )
    }

    /// Registers undo for deleting (archiving) a mod. Undo restores the mod's
    /// most recent deleted archive; redo deletes it again. Each direction skips
    /// if the same copy is no longer there, or if another copy has taken its
    /// place, so a later change is not clobbered. `actionName` names the
    /// originating action and is preserved across the undo/redo cycle.
    static func registerModDeletion(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        copy: ModUndoTarget,
        actionName: String = AppStrings.Undo.deleteMod
    ) {
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation
                          || viewModel.state.deletedMod(copy) != nil
                else {
                    return
                }
                registerModRestoration(
                    in: undoManager,
                    viewModel: viewModel,
                    copy: copy,
                    actionName: actionName
                )
                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    service.restoreDeletedModResult(copy)
                }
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
        copy: ModUndoTarget,
        actionName: String = AppStrings.Undo.restoreMod
    ) {
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation
                          || viewModel.state.installedMod(copy) != nil
                else {
                    return
                }
                registerModDeletion(
                    in: undoManager,
                    viewModel: viewModel,
                    copy: copy,
                    actionName: actionName
                )
                viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                    service.deleteInstalledModResult(copy)
                }
            }
        }
        undoManager.setActionName(actionName)
    }

    /// Registers undo for an action that created or removed a Mod Set.
    ///
    /// `deleted` describes the state the action produced: `true` when the set
    /// was deleted (undo restores it), `false` when it was created/duplicated
    /// (undo deletes it). The undo runs only when the set's presence still
    /// matches what the action produced, so a later change is not clobbered.
    static func registerModSetExistence(
        in undoManager: UndoManager,
        viewModel: ModManagerViewModel,
        set: ModSet,
        deleted: Bool,
        actionName: String
    ) {
        let generation = viewModel.state.modsFolderGeneration
        undoManager.registerUndo(withTarget: viewModel) { viewModel in
            MainActor.assumeIsolated {
                let exists = viewModel.state.modSets.contains { $0.id == set.id }
                guard viewModel.state.modsFolderGeneration == generation,
                      viewModel.hasPendingUndoOperation || exists == !deleted
                else {
                    return
                }

                registerModSetExistence(
                    in: undoManager,
                    viewModel: viewModel,
                    set: set,
                    deleted: !deleted,
                    actionName: actionName
                )

                if deleted {
                    viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                        service.restoreModSetResult(set)
                    }
                } else {
                    viewModel.enqueueUndoOperation(inFolderGeneration: generation) { service in
                        service.deleteModSetResult(id: set.id)
                    }
                }
            }
        }

        undoManager.setActionName(actionName)
    }
}
