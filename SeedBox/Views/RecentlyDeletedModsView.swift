import SwiftUI

struct RecentlyDeletedModsView: View {
    var archivedMods: [ArchivedModInfo]
    var currentMods: [ModInfo]
    var restore: ([ArchivedModInfo]) -> Void
    var deletePermanently: ([ArchivedModInfo]) -> Void
    var revealInFinder: () -> Void
    var pruneExpiredArchives: () -> Void

    @State private var browser = ArchivedModBrowser(reasonFilter: .deleted)
    @State private var previewedFileURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            if archivedMods.isEmpty {
                ContentUnavailableView(
                    AppStrings.Library.noRecentlyDeletedMods,
                    systemImage: "trash"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    TextField(AppStrings.RestoreHistory.searchPlaceholder, text: $browser.searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220, maxWidth: 340)

                    Text(AppStrings.RestoreHistory.filteredSummary(
                        count: visibleMods.count,
                        total: archivedMods.count
                    ))
                    .foregroundStyle(.secondary)

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if visibleMods.isEmpty {
                    ContentUnavailableView(
                        AppStrings.RestoreHistory.noMatchingArchivedMods,
                        systemImage: "magnifyingglass"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ArchivedModsTable(
                        archivedMods: visibleMods,
                        currentMods: currentMods,
                        showsReasonColumn: false,
                        selectedArchiveIDs: $browser.selectedArchiveIDs,
                        previewedFileURL: $previewedFileURL
                    )
                }

                Divider()

                HStack {
                    ArchivedModActions(
                        selectedMods: browser.selectedMods(in: archivedMods),
                        hasArchivedMods: !archivedMods.isEmpty,
                        restore: restore,
                        deletePermanently: deletePermanently,
                        revealInFinder: revealInFinder,
                        pruneExpiredArchives: pruneExpiredArchives
                    )

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var visibleMods: [ArchivedModInfo] {
        browser.visibleMods(in: archivedMods)
    }
}

struct SmartModSetEmptyState: View {
    var selection: ModLibrarySelection
    var state: ModManagerState

    var body: some View {
        ContentUnavailableView(
            AppStrings.Library.noMatchingMods,
            systemImage: selection.systemImage(in: state)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
