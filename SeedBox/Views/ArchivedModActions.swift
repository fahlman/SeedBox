import SwiftUI

/// The buttons under a list of archived mods. Deleting them for good is
/// confirmed here, so every list asks the same question.
struct ArchivedModActions: View {
    var selectedMods: [ArchivedModInfo]
    var hasArchivedMods: Bool
    var restore: ([ArchivedModInfo]) -> Void
    var deletePermanently: ([ArchivedModInfo]) -> Void
    var revealInFinder: () -> Void
    var pruneExpiredArchives: () -> Void

    @State private var pendingDelete = [ArchivedModInfo]()
    @State private var isConfirmingDelete = false

    var body: some View {
        HStack {
            Button {
                restore(selectedMods)
            } label: {
                Label(AppStrings.RestoreHistory.restore, systemImage: "arrow.uturn.backward")
            }
            .disabled(selectedMods.isEmpty)

            Button(role: .destructive) {
                pendingDelete = selectedMods
                isConfirmingDelete = true
            } label: {
                Label(AppStrings.RestoreHistory.deletePermanently, systemImage: "trash")
            }
            .disabled(selectedMods.isEmpty)

            Button {
                revealInFinder()
            } label: {
                Label(AppStrings.RestoreHistory.revealInFinder, systemImage: "eye")
            }

            Button {
                pruneExpiredArchives()
            } label: {
                Label(AppStrings.RestoreHistory.pruneExpiredArchives, systemImage: "archivebox")
            }
            .disabled(!hasArchivedMods)
        }
        .confirmationDialog(
            AppStrings.RestoreHistory.deleteConfirmationTitle(count: pendingDelete.count),
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button(AppStrings.RestoreHistory.deletePermanently, role: .destructive) {
                deletePermanently(pendingDelete)
                pendingDelete = []
            }

            Button(AppStrings.Common.cancel, role: .cancel) {
                pendingDelete = []
            }
        } message: {
            Text(AppStrings.RestoreHistory.deleteConfirmationMessage(count: pendingDelete.count))
        }
    }
}
