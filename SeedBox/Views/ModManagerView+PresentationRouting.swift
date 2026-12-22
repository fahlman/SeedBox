import SwiftUI

extension ModManagerView {
    @ViewBuilder
    func sheetContent(
        for sheet: ModManagerSheet,
        presentationState: ModManagerPresentationState
    ) -> some View {
        switch sheet {
        case .modSetEditor(let mode):
            ModSetNameSheet(
                mode: mode,
                availableBaseSets: presentationState.availableBaseSets(
                    forEditing: mode.editingSetID
                ),
                onCancel: {
                    presentation.dismissSheet()
                },
                onCommit: { details in
                    Task {
                        await commitModSetEditor(mode: mode, details: details)
                    }
                }
            )
        case .importPreview(let session):
            ModImportPreviewSheet(
                preview: session.preview,
                cancel: {
                    session.discardInBackground()
                    presentation.dismissSheet()
                },
                install: {
                    installPreviewedMods(session)
                }
            )
        case .sourceCleanup(let offer):
            SourceCleanupOfferSheet(
                offer: offer,
                remembersChoice: $presentation.remembersSourceCleanupChoice,
                keepFiles: {
                    Task {
                        await viewModel.keepSourceFiles(
                            for: offer,
                            remembersChoice: presentation.remembersSourceCleanupChoice
                        )
                    }
                    presentation.dismissSheet()
                },
                moveToTrash: {
                    Task {
                        await viewModel.moveSourceFilesToTrash(
                            for: offer,
                            remembersChoice: presentation.remembersSourceCleanupChoice
                        )
                    }
                },
                dismissNotice: {
                    Task {
                        await viewModel.dismissSourceCleanupOffer()
                    }
                    presentation.dismissSheet()
                }
            )
        case .problems:
            ProblemsSheet(
                dataStoreIssues: presentationState.state.dataStoreIssues,
                dependencyIssues: presentationState.problemSummary.dependencyIssues,
                invalidFolders: presentationState.problemSummary.invalidFolders,
                duplicateGroups: presentationState.problemSummary.duplicateGroups,
                smapiVersionIssues: presentationState.problemSummary.smapiVersionIssues,
                detectedSMAPIVersion: presentationState.problemSummary.detectedSMAPIVersion,
                lastSessionIssues: presentationState.state.lastSessionIssues,
                lastSessionDate: presentationState.state.lastSessionReport?.generatedAt,
                modPageURLs: presentationState.state.knownModPageURLs,
                canStartBisection: presentationState.canManageMods
                    && presentationState.state.bisectionSession == nil
                    && presentationState.state.mods.filter(\.isEnabled).count >= 2,
                canManageMods: presentationState.canManageMods,
                resolveDuplicates: resolveDuplicateGroup,
                disableMod: { mod in
                    setMod(mod, enabled: false)
                },
                startBisection: startBisection,
                close: {
                    presentation.dismissSheet()
                }
            )
        case .activity:
            ActivitySheet(
                auditTrail: presentationState.auditTrail,
                close: {
                    presentation.dismissSheet()
                }
            )
        case .restoreHistory:
            RestoreHistorySheet(
                archivedMods: presentationState.state.archivedMods,
                currentMods: presentationState.state.mods,
                archiveSummary: presentationState.archiveSummary,
                restore: restoreArchivedMods,
                deletePermanently: deleteArchivedMods,
                revealInFinder: viewModel.revealArchivedModsFolder,
                pruneExpiredArchives: pruneExpiredArchives,
                close: {
                    presentation.dismissSheet()
                }
            )
        case .modSetComparison(let comparison):
            ModSetComparisonSheet(comparison: comparison) {
                presentation.dismissSheet()
            }
        case .bisection:
            if let session = presentationState.state.bisectionSession {
                BisectionSheet(
                    session: session,
                    mods: presentationState.state.mods,
                    reportResult: { problemOccurred in
                        Task {
                            await viewModel.recordBisectionResult(
                                problemOccurred: problemOccurred,
                                forStep: session.step
                            )
                        }
                    },
                    cancel: {
                        Task {
                            await viewModel.cancelBisection()
                        }
                    }
                )
            }
        }
    }

    var activeSheet: Binding<ModManagerSheet?> {
        Binding(
            get: {
                presentation.sheet
            },
            set: { sheet in
                if sheet == nil {
                    switch presentation.sheet {
                    case .importPreview(let session):
                        session.discardInBackground()
                    case .sourceCleanup:
                        Task {
                            await viewModel.dismissSourceCleanupOffer()
                        }
                    default:
                        break
                    }
                }
                presentation.sheet = sheet
            }
        )
    }

    /// Shows the current alert on the window, or on the sheet covering it: a
    /// window can't show an alert while it has a sheet open.
    func showingAlerts(
        on content: some View,
        isSheet: Bool,
        presentationState: ModManagerPresentationState
    ) -> some View {
        content.alert(
            presentation.alert?.title ?? AppStrings.Alerts.dependencyWarning,
            isPresented: alertIsPresented(isSheet: isSheet),
            presenting: presentation.alert,
            actions: alertActions,
            message: { alert in
                alertMessage(for: alert, presentationState: presentationState)
            }
        )
    }

    @ViewBuilder
    func alertActions(for alert: ModManagerAlert) -> some View {
        switch alert {
        case .deleteMod(let mod):
            Button(AppStrings.Common.delete, role: .destructive) {
                presentation.dismissAlert()
                Task {
                    let didDelete = await viewModel.deleteMod(mod)
                    if didDelete {
                        removeSelectedModID(mod.id)
                    }
                    // Undo can't bring a mod back while another copy of it is installed.
                    let copy = ModUndoTarget(mod)
                    if didDelete, viewModel.state.deletedMod(copy) != nil, let undoManager {
                        ModUndoRegistrar.registerModDeletion(
                            in: undoManager,
                            viewModel: viewModel,
                            copy: copy
                        )
                    }
                }
            }

            Button(AppStrings.Common.cancel, role: .cancel) {
                presentation.dismissAlert()
            }
        case .deleteModSet(let set):
            Button(AppStrings.Common.delete, role: .destructive) {
                presentation.dismissAlert()
                Task {
                    let dependents = ModSetResolver.sets(
                        directlyInheritingFrom: set.id,
                        in: viewModel.state.modSets
                    )
                    let didDelete = await viewModel.deleteModSet(set)
                    if didDelete, let undoManager {
                        ModUndoRegistrar.registerModSetExistence(
                            in: undoManager,
                            viewModel: viewModel,
                            set: set,
                            dependents: dependents,
                            deleted: true,
                            actionName: AppStrings.Undo.deleteModSet
                        )
                    }
                }
            }

            Button(AppStrings.Common.cancel, role: .cancel) {
                presentation.dismissAlert()
            }
        case .switchModSet(let set):
            Button(AppStrings.Alerts.switchModSet) {
                presentation.dismissAlert()
                selectModSet(id: set.id)
            }

            Button(AppStrings.Common.cancel, role: .cancel) {
                presentation.dismissAlert()
            }
        case .importModSet(let pending):
            Button(AppStrings.Alerts.importAction) {
                presentation.dismissAlert()
                Task {
                    await viewModel.finishModSetImport(pending, adding: true)
                }
            }

            Button(AppStrings.Common.cancel, role: .cancel) {
                presentation.dismissAlert()
                Task {
                    await viewModel.finishModSetImport(pending, adding: false)
                }
            }
        case .dependency(let confirmation):
            Button(AppStrings.Common.cancel, role: .cancel) {
                presentation.dismissAlert()
            }

            if let repairTitle = confirmation.repairTitle,
               let repairAction = confirmation.repairAction {
                Button(repairTitle, role: confirmation.repairRole) {
                    performDependencyAction(repairAction)
                }
            }

            Button(confirmation.confirmTitle, role: confirmation.confirmRole) {
                performDependencyAction(confirmation.action)
            }
        case .lastSessionNotice:
            Button(AppStrings.Alerts.reviewProblems) {
                presentation.dismissAlert()
                openRoute(.problems)
                Task {
                    await viewModel.dismissLastSessionNotice()
                }
            }

            Button(AppStrings.Alerts.notNow, role: .cancel) {
                presentation.dismissAlert()
                Task {
                    await viewModel.dismissLastSessionNotice()
                }
            }
        case .actionNotice:
            Button(AppStrings.Common.ok) {
                presentation.dismissAlert()
            }
        }
    }

    @ViewBuilder
    func alertMessage(
        for alert: ModManagerAlert,
        presentationState: ModManagerPresentationState
    ) -> some View {
        switch alert {
        case .deleteMod(let mod):
            Text(AppStrings.Alerts.deleteModMessage(
                mod.displayName,
                retentionDays: presentationState.archiveRetentionDays
            ))
        case .deleteModSet(let set):
            Text(AppStrings.Alerts.deleteModSetMessage(
                set.name,
                dependentNames: presentationState.dependentSetNames(of: set)
            ))
        case .switchModSet:
            Text(AppStrings.Alerts.switchModSetMessage)
        case .importModSet(let pending):
            Text(
                ModSetImportSummary(document: pending.document, state: presentationState.state)
                    .message
            )
        case .dependency(let confirmation):
            Text(confirmation.message)
        case .lastSessionNotice(let notice):
            Text(lastSessionNoticeMessage(for: notice))
        case .actionNotice(let notice):
            if let detail = notice.detail {
                Text(detail)
            }
        }
    }

    func lastSessionNoticeMessage(for notice: LastSessionNotice) -> String {
        var sentences: [String] = []
        if notice.skippedModCount > 0 {
            sentences.append(AppStrings.Alerts.lastSessionSkippedMods(count: notice.skippedModCount))
        }
        if notice.erroringModCount > 0 {
            sentences.append(AppStrings.Alerts.lastSessionErroringMods(count: notice.erroringModCount))
        }
        return sentences.joined(separator: " ")
    }

    private func alertIsPresented(isSheet: Bool) -> Binding<Bool> {
        Binding(
            get: { presentation.alert != nil && isSheet == (presentation.sheet != nil) },
            set: { isPresented in
                if !isPresented {
                    if case .lastSessionNotice = presentation.alert {
                        Task {
                            await viewModel.dismissLastSessionNotice()
                        }
                    }
                    presentation.dismissAlert()
                }
            }
        )
    }
}
