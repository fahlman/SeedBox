import SwiftUI
import UniformTypeIdentifiers

struct ModManagerView: View {
    var viewModel: ModManagerViewModel
    var settingsNavigation: SettingsNavigation
    @Binding var searchText: String
    @Binding var libraryFilter: ModLibraryFilter?
    @Binding var selectedModIDs: Set<String>
    @State var presentation = ModManagerViewPresentation()
    @Environment(\.undoManager) var undoManager
    @Environment(\.openSettings) var openSettings
    @Environment(\.appearsActive) var appearsActive

    static var addableModContentTypes: [UTType] {
        var contentTypes: [UTType] = [.folder]
        if let zipType = UTType(filenameExtension: "zip") {
            contentTypes.append(zipType)
        }
        return contentTypes
    }

    var presentationState: ModManagerPresentationState {
        ModManagerPresentationState(
            state: viewModel.state,
            searchText: searchText,
            selectedModIDs: selectedModIDs,
            libraryFilter: libraryFilter,
            isBusyAddingMods: presentation.isBusyAddingMods,
            highlightedModSetID: presentation.highlightedModSetID
        )
    }

    var body: some View {
        // Built once per render pass; rebuilding it on each access would
        // reconstruct the dependency graph and re-run the search filter.
        let presentationState = presentationState

        let content = showingAlerts(
            on: windowContent(presentationState),
            isSheet: false,
            presentationState: presentationState
        )

        // One chain of all of these takes the compiler too long.
        let contentWithDialogs = showingFileDialogs(on: content, presentationState)
        let contentWithNotices = showingSheetsAndNotices(on: contentWithDialogs, presentationState)
        return followingLibrary(on: contentWithNotices, presentationState)
            .focusedValue(\.modManagerCommandContext, commandContext(presentationState))
    }

    private func showingFileDialogs(
        on content: some View,
        _ presentationState: ModManagerPresentationState
    ) -> some View {
        content
            .background(.background)
            .overlay {
                dropOverlay(presentationState)
            }
            .dropDestination(for: URL.self) { urls, _ in
                installDroppedMods(from: urls)
            } isTargeted: { isTargeted in
                presentation.isDropTargeted = isTargeted
            }
            .toolbar {
                toolbarContent(presentationState)
            }
            .task(id: presentation.addModsActivity) {
                await showAddModsActivity()
            }
            .searchable(
                text: $searchText,
                placement: .toolbar,
                prompt: AppStrings.Search.prompt
            )
            // The starting folder reaches every dialog attached before it, so
            // this one comes first and macOS chooses where the others open.
            .fileImporter(
                isPresented: $presentation.isChoosingModsFolder,
                allowedContentTypes: [.folder]
            ) { result in
                switch result {
                case .success(let url):
                    Task {
                        await viewModel.chooseModsFolder(url)
                    }
                case .failure(let error):
                    viewModel.recordModsFolderSelectionError(error)
                }
            }
            .fileDialogDefaultDirectory(viewModel.install.modDirectoryURL)
            .fileImporter(
                isPresented: $presentation.isAddingMods,
                allowedContentTypes: Self.addableModContentTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    previewMods(from: urls)
                case .failure(let error):
                    viewModel.recordAddModsSelectionError(error)
                }
            }
            .fileImporter(
                isPresented: $presentation.isImportingModSet,
                allowedContentTypes: [SeedBoxSetDocument.contentType]
            ) { result in
                switch result {
                case .success(let url):
                    Task {
                        await viewModel.reviewModSetImport(fromFileAt: url)
                    }
                case .failure(let error):
                    viewModel.recordModSetImportSelectionError(error)
                }
            }
            .fileExporter(
                isPresented: $presentation.isExportingModSet,
                item: presentation.exportedModSet,
                contentTypes: [SeedBoxSetDocument.contentType],
                defaultFilename: presentation.exportedModSet?.suggestedFileName
            ) { result in
                let setName = presentation.exportedModSet?.name
                presentation.exportedModSet = nil

                switch result {
                case .success:
                    if let setName {
                        Task {
                            await viewModel.recordModSetExported(named: setName)
                        }
                    }
                case .failure(let error):
                    Task {
                        await viewModel.recordModSetExportError(error)
                    }
                }
            } onCancellation: {
                presentation.exportedModSet = nil
            }
    }

    private func showingSheetsAndNotices(
        on content: some View,
        _ presentationState: ModManagerPresentationState
    ) -> some View {
        content
            .sheet(item: activeSheet) { sheet in
                showingAlerts(
                    on: sheetContent(for: sheet, presentationState: presentationState),
                    isSheet: true,
                    presentationState: presentationState
                )
            }
            .onChange(of: presentation.sheet?.id) {
                updateSheet()
            }
            .onChange(of: presentationState.state.pendingSourceCleanupOffer?.id) {
                updateSheet()
            }
            .onChange(of: presentationState.state.bisectionSession) {
                updateSheet()
            }
            .onChange(of: presentationState.canManageMods) {
                updateSheet()
            }
            .onChange(of: presentationState.state.pendingLastSessionNotice?.id) {
                syncLastSessionNotice()
            }
            .onChange(of: presentationState.state.pendingActionNotice?.id) {
                syncActionNotice()
            }
            .onChange(of: presentationState.state.pendingModSetImports) {
                syncModSetImport()
            }
            .onChange(of: appearsActive) {
                syncActionNotice()
            }
            .onChange(of: presentation.alert?.id) {
                syncModSetImport()
                syncActionNotice()
                syncLastSessionNotice()
                syncAppShortcutRequest()
            }
    }

    /// Keeps the window up to date with the library, from the moment it opens.
    private func followingLibrary(
        on content: some View,
        _ presentationState: ModManagerPresentationState
    ) -> some View {
        content
            .onChange(of: presentationState.state.modsDirectoryPath) {
                // A mod in the new folder can have the same ID, and undoing
                // something done in the old one would change it.
                undoManager?.removeAllActions(withTarget: viewModel)
            }
            .onChange(of: presentationState.state.hasLoadedMods) {
                syncModSetImport()
                syncLaunchModUpdateCheck(presentationState)
            }
            .onAppear {
                updateSheet()
                syncLastSessionNotice()
                syncActionNotice()
                syncModSetImport()
                syncLaunchModUpdateCheck(presentationState)
                syncAppShortcutRequest()
            }
            .onReceive(NotificationCenter.default.publisher(for: SeedBoxShortcutRouter.didRequestShortcutNotification)) { _ in
                syncAppShortcutRequest()
            }
            .onChange(of: viewModel.hasLoadedLibrary) {
                syncAppShortcutRequest()
            }
    }

    @ViewBuilder
    private func windowContent(_ presentationState: ModManagerPresentationState) -> some View {
        if presentationState.canManageMods {
            NavigationSplitView {
                ModLibrarySidebar(
                    presentationState: presentationState,
                    selectItem: selectLibraryItem,
                    highlightItem: highlightLibraryItem,
                    applyHighlightedSet: applyHighlightedModSet,
                    stopHighlighting: { presentation.highlightedModSetID = nil }
                )
            } detail: {
                managedContent(presentationState)
            }
        } else {
            SetupEmptyState(
                readiness: presentationState.readiness,
                modFolderName: viewModel.modFolderName,
                chooseModsFolder: chooseModsFolder,
                createModFolder: createModFolder
            )
        }
    }

    @ViewBuilder
    private func managedContent(_ presentationState: ModManagerPresentationState) -> some View {
        if presentationState.librarySelection == .filter(.builtInSmart(.recentlyDeleted)) {
            RecentlyDeletedModsView(
                archivedMods: ModLibrarySelection.recentlyDeletedArchivedMods(in: presentationState.state),
                currentMods: presentationState.state.mods,
                restore: restoreArchivedMods,
                deletePermanently: deleteArchivedMods,
                revealInFinder: viewModel.revealArchivedModsFolder,
                pruneExpiredArchives: pruneExpiredArchives
            )
        } else {
            switch presentationState.emptyModListReason {
            case .noSearchResults:
                ContentUnavailableView.search(text: presentationState.searchText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .emptySmartModSet:
                SmartModSetEmptyState(
                    selection: presentationState.librarySelection,
                    state: presentationState.state
                )
            case .noInstalledMods, nil:
                modListContent(presentationState)
            }
        }
    }

    private func modListContent(_ presentationState: ModManagerPresentationState) -> some View {
        HStack(spacing: 0) {
            ModList(
                mods: presentationState.filteredMods,
                canManageMods: presentationState.canManageMods,
                canAddMods: presentationState.canAddMods,
                showsStateColumn: presentationState.canShowDisplayedModStates,
                canEditModStates: presentationState.canEditDisplayedModStates,
                modFolderName: viewModel.modFolderName,
                selectedModIDs: $selectedModIDs,
                availableUpdate: presentationState.state.availableUpdate(for:),
                inheritanceContext: presentationState.selectedSetInheritanceContext,
                canRevertToBase: presentationState.canRevertToBase,
                addMods: addMods,
                requestSetMods: requestSetMods,
                revealMod: viewModel.revealMod,
                requestDeleteMod: requestDeleteMod,
                revertModToBase: revertModToBase
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if presentation.isShowingModInspector, let selectedMod = presentationState.selection.mod {
                Divider()
                ModDetailInspector(
                    mod: selectedMod,
                    dependencyStatuses: presentationState.selection.dependencyStatuses,
                    dependents: presentationState.selection.dependents,
                    previousArchivedVersion: presentationState.selection.previousArchivedVersion,
                    archivedVersions: presentationState.selection.archivedVersions,
                    duplicateGroups: presentationState.selection.duplicateGroups,
                    availableUpdate: presentationState.selection.availableUpdate,
                    dependencyPageURLs: presentationState.selection.dependencyPageURLs,
                    lastSessionIssue: presentationState.selection.lastSessionIssue,
                    archiveSummary: presentationState.archiveSummary,
                    restorePreviousVersion: restorePreviousVersion,
                    showRestoreHistory: {
                        openRoute(.restoreHistory)
                    },
                    revealSelectedMod: revealSelectedMod,
                    pruneExpiredArchives: pruneExpiredArchives
                )
                .frame(minWidth: 280, idealWidth: 340, maxWidth: 420)
            }
        }
    }

    @ViewBuilder
    private func dropOverlay(_ presentationState: ModManagerPresentationState) -> some View {
        if presentation.isDropTargeted && presentationState.canAddMods {
            Rectangle()
                .fill(Color.accentColor.opacity(0.08))
                .overlay {
                    Rectangle()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
