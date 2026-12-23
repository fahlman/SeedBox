import SwiftUI

struct ArchivedModsTable: View {
    var archivedMods: [ArchivedModInfo]
    var currentMods: [ModInfo]
    var showsReasonColumn: Bool
    @Binding var selectedArchiveIDs: Set<ArchivedModInfo.ID>

    var body: some View {
        Table(archivedMods, selection: $selectedArchiveIDs) {
            TableColumn(AppStrings.RestoreHistory.modColumn) { archivedMod in
                VStack(alignment: .leading, spacing: 2) {
                    Text(archivedMod.displayName)
                        .fontWeight(.semibold)
                        .lineLimit(1)

                    Text(installStateText(for: archivedMod))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .width(min: 180, ideal: 240, max: 320)

            TableColumn(AppStrings.RestoreHistory.versionColumn) { archivedMod in
                Text(archivedMod.versionText)
            }
            .width(min: 90, ideal: 110, max: 150)

            if showsReasonColumn {
                TableColumn(AppStrings.RestoreHistory.reasonColumn) { archivedMod in
                    Text(reasonText(for: archivedMod))
                }
                .width(min: 100, ideal: 130, max: 160)
            }

            TableColumn(AppStrings.RestoreHistory.archivedColumn) { archivedMod in
                Text(dateText(for: archivedMod))
            }
            .width(min: 150, ideal: 180, max: 230)

            TableColumn(AppStrings.RestoreHistory.folderColumn) { archivedMod in
                Text(archivedMod.enabledFolderName)
                    .lineLimit(1)
            }
        }
    }

    private func installStateText(for archivedMod: ArchivedModInfo) -> String {
        guard let currentMod = ModArchive.currentMod(for: archivedMod, in: currentMods) else {
            return AppStrings.RestoreHistory.deleted
        }

        return AppStrings.RestoreHistory.currentlyInstalled(currentMod.versionText)
    }

    private func reasonText(for archivedMod: ArchivedModInfo) -> String {
        archivedMod.reason?.archiveBrowserDisplayText ?? AppStrings.ModInspector.archived
    }

    private func dateText(for archivedMod: ArchivedModInfo) -> String {
        guard let archivedDate = archivedMod.archivedDate else {
            return AppStrings.RestoreHistory.unknownDate
        }

        return archivedDate.formatted(date: .abbreviated, time: .shortened)
    }
}
