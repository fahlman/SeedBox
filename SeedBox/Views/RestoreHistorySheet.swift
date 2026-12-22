import SwiftUI

struct RestoreHistorySheet: View {
    var archivedMods: [ArchivedModInfo]
    var currentMods: [ModInfo]
    var archiveSummary: ModArchiveSummary
    var restore: ([ArchivedModInfo]) -> Void
    var deletePermanently: ([ArchivedModInfo]) -> Void
    var revealInFinder: () -> Void
    var pruneExpiredArchives: () -> Void
    var close: () -> Void

    @State private var browser = ArchivedModBrowser()
    @State private var previewedFileURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            if archivedMods.isEmpty {
                ContentUnavailableView(
                    AppStrings.RestoreHistory.noArchivedMods,
                    systemImage: "archivebox"
                )
                .frame(minHeight: 320)
            } else {
                archiveControls

                if visibleMods.isEmpty {
                    ContentUnavailableView(
                        AppStrings.RestoreHistory.noMatchingArchivedMods,
                        systemImage: "magnifyingglass"
                    )
                    .frame(minHeight: 320)
                } else {
                    ArchivedModsTable(
                        archivedMods: visibleMods,
                        currentMods: currentMods,
                        showsReasonColumn: true,
                        selectedArchiveIDs: $browser.selectedArchiveIDs,
                        previewedFileURL: $previewedFileURL
                    )
                    .frame(minHeight: 260)

                    comparisonSection
                }
            }

            footer
        }
        .padding(24)
        .frame(minWidth: 780, minHeight: 520)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(AppStrings.RestoreHistory.title)
                .font(.title3)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)

            Text(AppStrings.RestoreHistory.summary(
                count: archiveSummary.archivedModCount,
                size: archiveSummary.formattedSize
            ))
            .foregroundStyle(.secondary)
        }
    }

    private var archiveControls: some View {
        HStack(spacing: 12) {
            TextField(AppStrings.RestoreHistory.searchPlaceholder, text: $browser.searchText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 220)

            Picker(AppStrings.RestoreHistory.reasonColumn, selection: $browser.reasonFilter) {
                ForEach(ArchivedModReasonFilter.allCases) { filter in
                    Text(filter.title)
                        .tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)

            Spacer()

            Text(AppStrings.RestoreHistory.filteredSummary(
                count: visibleMods.count,
                total: archivedMods.count
            ))
            .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            ArchivedModActions(
                selectedMods: selectedArchivedMods,
                hasArchivedMods: archiveSummary.archivedModCount > 0,
                restore: restore,
                deletePermanently: deletePermanently,
                revealInFinder: revealInFinder,
                pruneExpiredArchives: pruneExpiredArchives
            )

            Spacer()

            SheetCloseButton(close: close)
        }
    }

    private var comparisonSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(AppStrings.RestoreHistory.comparisonHeading)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)

                    Spacer()

                    if let selectedArchivedMod {
                        ArchivedModPreviewButtons(
                            archivedMod: selectedArchivedMod,
                            previewedFileURL: $previewedFileURL
                        )
                    }
                }

                if let comparison = selectedComparison {
                    comparisonContent(comparison)
                } else {
                    Text(AppStrings.RestoreHistory.comparisonSelectOne)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func comparisonContent(_ comparison: ArchivedModComparison) -> some View {
        Text(comparisonSummary(comparison))
            .font(.callout)
            .foregroundStyle(.secondary)

        if comparison.hasDifferences {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    // Empty corner cell; verbatim so it is not extracted as a
                    // localizable string.
                    Text(verbatim: "")
                    Text(AppStrings.ModInspector.archived)
                        .fontWeight(.semibold)
                    Text(AppStrings.RestoreHistory.comparisonInstalledColumn)
                        .fontWeight(.semibold)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                ForEach(comparison.differences, id: \.field) { difference in
                    GridRow {
                        Text(fieldLabel(difference.field))
                            .foregroundStyle(.secondary)
                        Text(difference.archivedValue ?? AppStrings.RestoreHistory.comparisonNoValue)
                        Text(difference.installedValue ?? AppStrings.RestoreHistory.comparisonNoValue)
                    }
                    .font(.callout)
                }
            }
            .textSelection(.enabled)
        }
    }

    private var selectedComparison: ArchivedModComparison? {
        selectedArchivedMod.map {
            ArchivedModComparison.compare($0, against: currentMods)
        }
    }

    /// The archived mod to compare and preview, when exactly one is selected.
    private var selectedArchivedMod: ArchivedModInfo? {
        selectedArchivedMods.count == 1 ? selectedArchivedMods.first : nil
    }

    private func comparisonSummary(_ comparison: ArchivedModComparison) -> String {
        switch comparison.installStatus {
        case .notInstalled:
            return AppStrings.RestoreHistory.comparisonNotInstalled
        case .installed:
            guard comparison.hasDifferences else {
                return AppStrings.RestoreHistory.comparisonMatches
            }

            switch comparison.versionRelation {
            case .archivedIsOlder:
                return AppStrings.RestoreHistory.comparisonArchivedOlder
            case .archivedIsNewer:
                return AppStrings.RestoreHistory.comparisonArchivedNewer
            case .same, .unknown:
                return AppStrings.RestoreHistory.comparisonSameVersion
            }
        }
    }

    private func fieldLabel(_ field: ArchivedModComparison.Field) -> String {
        switch field {
        case .name:
            return AppStrings.RestoreHistory.comparisonFieldName
        case .version:
            return AppStrings.RestoreHistory.versionColumn
        case .uniqueID:
            return AppStrings.RestoreHistory.comparisonFieldUniqueID
        case .updateKeys:
            return AppStrings.RestoreHistory.comparisonFieldUpdateKeys
        case .dependencies:
            return AppStrings.ModInspector.dependenciesSection
        case .contentPackFor:
            return AppStrings.RestoreHistory.comparisonFieldContentPack
        }
    }

    private var visibleMods: [ArchivedModInfo] {
        browser.visibleMods(in: archivedMods)
    }

    private var selectedArchivedMods: [ArchivedModInfo] {
        browser.selectedMods(in: archivedMods)
    }
}
