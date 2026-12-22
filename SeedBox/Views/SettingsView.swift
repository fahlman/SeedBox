import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var viewModel: ModManagerViewModel
    var settingsNavigation: SettingsNavigation
    @Bindable var menuBarCompanion: MenuBarCompanionState
    @State private var isChoosingModsFolder = false
    @State private var isChoosingLogFolder = false
    @State private var isCheckingForModUpdates = false
    @State private var diagnosticsSummary = CrashDiagnosticsSummary.empty
    @State private var diagnosticsStatus: StatusEvent?
    @State private var isExportingDiagnostics = false
    @State private var exportedDiagnostics: CrashDiagnosticsArchive?
    @State private var isSavingDiagnostics = false
    @State private var isConfirmingDiagnosticsDeletion = false
    @State private var modUpdateStatus: StatusEvent?
    @State private var actionNotice: ActionNotice?
    @State private var actionNotices = NoticeTurn<ActionNotice>()
    @Environment(\.appearsActive) private var appearsActive
    private var presentationState: ModManagerSettingsPresentationState {
        ModManagerSettingsPresentationState(viewModel: viewModel)
    }

    var body: some View {
        ScrollViewReader { scrollView in
            settingsForm
                .onChange(of: settingsNavigation.requestedSection, initial: true) {
                    guard let section = settingsNavigation.requestedSection else {
                        return
                    }
                    scrollView.scrollTo(section, anchor: .top)
                    settingsNavigation.requestedSection = nil
                }
        }
    }

    private var settingsForm: some View {
        Form {
            Section(AppStrings.Settings.managedModsFolderSection) {
                LabeledContent(AppStrings.Settings.folder) {
                    Text(presentationState.modFolderName)
                        .foregroundStyle(.secondary)
                }

                NativePathControl(url: presentationState.install.modDirectoryURL)
                    .frame(height: 28)
                    .help(presentationState.modsDirectoryPath)

                LabeledContent(presentationState.modFolderName) {
                    Label(
                        presentationState.readiness.modsFolderStatusText,
                        systemImage: presentationState.readiness.canManageMods ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .labelStyle(.tintedSymbol(presentationState.readiness.canManageMods ? .green : .orange))
                }

                LabeledContent(AppStrings.Settings.folderAccess) {
                    Label(
                        presentationState.hasSavedFolderAccess ? AppStrings.Settings.saved : AppStrings.Settings.notSaved,
                        systemImage: presentationState.hasSavedFolderAccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .labelStyle(.tintedSymbol(presentationState.hasSavedFolderAccess ? .green : .orange))
                }

                HStack {
                    Button {
                        isChoosingModsFolder = true
                    } label: {
                        Label(AppStrings.Setup.chooseFolder, systemImage: "folder")
                    }

                    Button {
                        viewModel.revealModsFolder()
                    } label: {
                        Label(AppStrings.Settings.reveal, systemImage: "eye")
                    }
                    .disabled(!presentationState.readiness.canManageMods)

                    Button {
                        Task {
                            await viewModel.createModFolder()
                        }
                    } label: {
                        Label(AppStrings.Setup.createFolder, systemImage: "folder.badge.plus")
                    }
                    .disabled(!presentationState.readiness.canCreateModFolder)

                    Spacer()
                }
            }

            Section(AppStrings.Settings.menuBarSection) {
                Toggle(AppStrings.MenuBar.showItem, isOn: $menuBarCompanion.isEnabled)

                Text(AppStrings.Settings.menuBarFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(AppStrings.Settings.addingModsSection) {
                Toggle(
                    AppStrings.Settings.moveModFilesToTrashAfterAddingMods,
                    isOn: settingBinding(
                        get: { viewModel.state.sourceCleanupSettings.moveModFilesToTrashAfterAddingMods },
                        set: viewModel.setMoveModFilesToTrashAfterAddingMods
                    )
                )

                Toggle(
                    AppStrings.Settings.suppressAddModsSuccessNotification,
                    isOn: settingBinding(
                        get: { viewModel.state.sourceCleanupSettings.suppressAddModsSuccessNotification },
                        set: viewModel.setSuppressAddModsSuccessNotification
                    )
                )
            }

            Section(AppStrings.Settings.smapiLogSection) {
                LabeledContent(AppStrings.Settings.logFolder) {
                    Label(
                        viewModel.state.hasSMAPILogFolderAccess
                            ? AppStrings.Settings.saved
                            : AppStrings.Settings.notSaved,
                        systemImage: viewModel.state.hasSMAPILogFolderAccess
                            ? "checkmark.circle.fill"
                            : "doc.text.magnifyingglass"
                    )
                    .labelStyle(.tintedSymbol(viewModel.state.hasSMAPILogFolderAccess ? .green : .secondary))
                }

                Text(AppStrings.Settings.smapiLogFooter)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Button {
                    isChoosingLogFolder = true
                } label: {
                    Label(AppStrings.Settings.chooseLogFolder, systemImage: "folder")
                }
                .fileImporter(
                    isPresented: $isChoosingLogFolder,
                    allowedContentTypes: [.folder]
                ) { result in
                    switch result {
                    case .success(let url):
                        Task {
                            await viewModel.chooseSMAPILogFolder(url)
                        }
                    case .failure(let error):
                        viewModel.recordSMAPILogFolderSelectionError(error)
                    }
                }
                .fileDialogDefaultDirectory(SMAPILogReader.defaultLogFolderURL)
            }

            Section(AppStrings.Settings.diagnosticsSection) {
                LabeledContent(AppStrings.Settings.storedDiagnostics) {
                    Text(AppStrings.Settings.diagnosticPayloadCount(diagnosticsSummary.payloadCount))
                        .foregroundStyle(.secondary)
                }

                if diagnosticsSummary.hasRecentPayloads() {
                    Label(
                        AppStrings.Settings.recentDiagnosticsAvailable,
                        systemImage: "waveform.path.ecg"
                    )
                    .labelStyle(.tintedSymbol(.orange))
                }

                if let mostRecentPayloadDate = diagnosticsSummary.mostRecentPayloadDate {
                    Text(AppStrings.Settings.mostRecentDiagnostic(
                        mostRecentPayloadDate.formatted(date: .abbreviated, time: .shortened)
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                Text(AppStrings.Settings.diagnosticsFooter)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack {
                    Button {
                        revealDiagnosticsFolder()
                    } label: {
                        Label(AppStrings.Settings.revealDiagnostics, systemImage: "eye")
                    }

                    exportDiagnosticsButton

                    Button(role: .destructive) {
                        isConfirmingDiagnosticsDeletion = true
                    } label: {
                        Label(AppStrings.Settings.deleteDiagnostics, systemImage: "trash")
                    }
                    .disabled(diagnosticsSummary.payloadCount == 0 || isExportingDiagnostics)

                    Spacer()
                }

                if let diagnosticsStatus {
                    Label(
                        diagnosticsStatus.message,
                        systemImage: diagnosticsStatus.severity == .error
                            ? "exclamationmark.triangle.fill"
                            : "checkmark.circle.fill"
                    )
                    .labelStyle(.tintedSymbol(diagnosticsStatus.severity == .error ? .red : .secondary))
                    .font(.callout)
                }
            }
            .id(SettingsSection.diagnostics)

            Section(AppStrings.Settings.modUpdatesSection) {
                Toggle(
                    AppStrings.Settings.checkForModUpdatesToggle,
                    isOn: settingBinding(
                        get: { viewModel.state.checksForModUpdates },
                        set: viewModel.setChecksForModUpdates
                    )
                )

                Text(AppStrings.Settings.modUpdatesPrivacyFooter)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Button {
                    checkForModUpdates()
                } label: {
                    if isCheckingForModUpdates {
                        Label {
                            Text(AppStrings.Status.checkingForModUpdates)
                        } icon: {
                            ProgressView()
                                .controlSize(.small)
                        }
                    } else {
                        Label(AppStrings.Settings.checkForUpdatesNow, systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(
                    isCheckingForModUpdates
                        || !viewModel.state.checksForModUpdates
                        || !presentationState.readiness.canManageMods
                )

                if let modUpdateStatus {
                    Label(
                        modUpdateStatus.message,
                        systemImage: modUpdateStatus.severity == .error
                            ? "exclamationmark.triangle.fill"
                            : "checkmark.circle.fill"
                    )
                    .labelStyle(.tintedSymbol(modUpdateStatus.severity == .error ? .red : .secondary))
                    .font(.callout)
                }

                if let smapiUpdate = viewModel.state.smapiUpdate {
                    HStack(spacing: 8) {
                        Label(
                            AppStrings.Status.smapiUpdateAvailable(smapiUpdate.latestVersion),
                            systemImage: "arrow.up.circle.fill"
                        )
                        .labelStyle(.tintedSymbol(.blue))

                        if let downloadURL = smapiUpdate.downloadURL {
                            Link(AppStrings.ModInspector.viewUpdatePage, destination: downloadURL)
                                .font(.callout)
                        }
                    }
                }
            }

            #if SEEDBOX_DIRECT
            AppUpdateSettingsSection()
            #endif

            Section(AppStrings.Settings.archivesSection) {
                Toggle(
                    AppStrings.Settings.automaticallyPruneExpiredArchives,
                    isOn: settingBinding(
                        get: { viewModel.state.archiveSettings.automaticallyPrunesExpiredArchives },
                        set: viewModel.setAutomaticallyPrunesExpiredArchives
                    )
                )

                Stepper(
                    value: settingBinding(
                        get: { viewModel.state.archiveSettings.normalizedRetentionDays },
                        set: viewModel.setArchiveRetentionDays
                    ),
                    in: 1...365
                ) {
                    LabeledContent(AppStrings.Settings.keepArchivedMods) {
                        Text(AppStrings.Settings.days(presentationState.archiveSettings.normalizedRetentionDays))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 560)
        .alert(
            actionNotice?.title ?? "",
            isPresented: Binding(
                get: { actionNotice != nil },
                set: { isPresented in
                    if !isPresented {
                        actionNotice = nil
                    }
                }
            ),
            presenting: actionNotice
        ) { _ in
            Button(AppStrings.Common.ok) {
                actionNotice = nil
            }
        } message: { notice in
            if let detail = notice.detail {
                Text(detail)
            }
        }
        .onChange(of: viewModel.state.pendingActionNotice?.id) {
            syncActionNotice()
        }
        .onChange(of: actionNotice?.id) {
            syncActionNotice()
        }
        .onChange(of: appearsActive) {
            syncActionNotice()
        }
        .onAppear(perform: refreshDiagnosticsSummary)
        .onReceive(NotificationCenter.default.publisher(for: CrashDiagnosticsCollector.didStorePayloadNotification)) { _ in
            Task { @MainActor in
                refreshDiagnosticsSummary()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: CrashDiagnosticsCollector.didDeletePayloadsNotification)) { _ in
            Task { @MainActor in
                refreshDiagnosticsSummary()
            }
        }
        .confirmationDialog(
            AppStrings.Settings.deleteDiagnosticsConfirmationTitle,
            isPresented: $isConfirmingDiagnosticsDeletion,
            titleVisibility: .visible
        ) {
            Button(AppStrings.Settings.deleteDiagnostics, role: .destructive) {
                deleteDiagnostics()
            }
        } message: {
            Text(AppStrings.Settings.deleteDiagnosticsConfirmationMessage)
        }
        .fileImporter(
            isPresented: $isChoosingModsFolder,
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
    }

    /// Shows why something chosen in Settings failed, when Settings is the
    /// active window. Otherwise the main window shows it.
    private func syncActionNotice() {
        guard appearsActive else {
            return
        }
        let notice = actionNotices.next(
            viewModel.state.pendingActionNotice,
            isAlertOpen: actionNotice != nil
        )
        guard let notice else {
            return
        }

        actionNotice = notice
        Task {
            await viewModel.dismissActionNotice(notice)
        }
    }

    /// Bridges a state-backed value and an async actor-routed setter into a
    /// SwiftUI binding.
    @MainActor
    private func settingBinding<Value: Sendable>(
        get: @escaping @MainActor @Sendable () -> Value,
        set: @escaping @MainActor @Sendable (Value) async -> Void
    ) -> Binding<Value> {
        Binding(get: get) { newValue in
            Task { @MainActor in
                await set(newValue)
            }
        }
    }

    @MainActor
    private func revealDiagnosticsFolder() {
        do {
            let diagnosticsDirectory = CrashDiagnosticsCollector.defaultDiagnosticsDirectory()
            try FileManager.default.createDirectory(
                at: diagnosticsDirectory,
                withIntermediateDirectories: true
            )
            NSWorkspace.shared.activateFileViewerSelecting([diagnosticsDirectory])
            refreshDiagnosticsSummary()
        } catch {
            diagnosticsStatus = StatusEvent(
                severity: .error,
                message: AppStrings.Status.couldNotRevealDiagnostics(error.localizedDescription)
            )
        }
    }

    private var exportDiagnosticsButton: some View {
        Button {
            exportDiagnostics()
        } label: {
            if isExportingDiagnostics {
                Label {
                    Text(AppStrings.Settings.exportDiagnostics)
                } icon: {
                    ProgressView()
                        .controlSize(.small)
                }
            } else {
                Label(AppStrings.Settings.exportDiagnostics, systemImage: "square.and.arrow.up")
            }
        }
        .disabled(isExportingDiagnostics)
        .fileExporter(
            isPresented: $isSavingDiagnostics,
            item: exportedDiagnostics,
            contentTypes: [.zip],
            defaultFilename: exportedDiagnostics?.fileName
        ) { result in
            finishExportingDiagnostics(result)
        } onCancellation: {
            exportedDiagnostics = nil
        }
    }

    private func exportDiagnostics() {
        let context = CrashDiagnosticsExportContext.current(state: viewModel.state)
        let temporaryDirectory = viewModel.install.temporaryDirectory
        isExportingDiagnostics = true
        Task {
            do {
                exportedDiagnostics = try await Task.detached(priority: .userInitiated) {
                    try CrashDiagnosticsExporter.makeArchive(
                        from: CrashDiagnosticsCollector.defaultDiagnosticsDirectory(),
                        temporaryDirectory: temporaryDirectory,
                        context: context
                    )
                }.value
                isSavingDiagnostics = true
            } catch {
                finishExportingDiagnostics(.failure(error))
            }
            isExportingDiagnostics = false
        }
    }

    private func finishExportingDiagnostics(_ result: Result<URL, any Error>) {
        let fileCount = exportedDiagnostics?.summary.supportFileCount ?? 0
        exportedDiagnostics = nil
        switch result {
        case .success:
            diagnosticsStatus = StatusEvent(
                severity: .info,
                message: AppStrings.Status.exportedDiagnostics(fileCount: fileCount)
            )
        case .failure(let error):
            diagnosticsStatus = StatusEvent(
                severity: .error,
                message: AppStrings.Status.couldNotExportDiagnostics(error.localizedDescription)
            )
        }
        refreshDiagnosticsSummary()
    }

    private func deleteDiagnostics() {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CrashDiagnosticsCollector.shared.deleteAllStoredPayloads()
                }.value
                diagnosticsStatus = StatusEvent(
                    severity: .info,
                    message: AppStrings.Status.deletedDiagnostics
                )
            } catch {
                diagnosticsStatus = StatusEvent(
                    severity: .error,
                    message: AppStrings.Status.couldNotDeleteDiagnostics(error.localizedDescription)
                )
            }
            refreshDiagnosticsSummary()
        }
    }

    private func refreshDiagnosticsSummary() {
        diagnosticsSummary = CrashDiagnosticsExporter.diagnosticSummary(
            in: CrashDiagnosticsCollector.defaultDiagnosticsDirectory()
        )
    }

    @MainActor
    private func checkForModUpdates() {
        guard !isCheckingForModUpdates else {
            return
        }

        isCheckingForModUpdates = true
        modUpdateStatus = StatusEvent(
            severity: .info,
            message: AppStrings.Status.checkingForModUpdates
        )

        Task { @MainActor in
            await viewModel.checkForModUpdates()
            modUpdateStatus = viewModel.state.activityStatus
                ?? StatusEvent(severity: viewModel.state.statusLineSeverity, message: viewModel.state.statusLineMessage)
            isCheckingForModUpdates = false
        }
    }
}
