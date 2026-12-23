import Foundation

/// A concise, safe snapshot of Seed Box state for the menu bar companion,
/// derived from ``ModManagerState`` without duplicating any business logic.
/// Carries only counts and the selected set name — never paths or diagnostics.
struct MenuBarStatus: Equatable, Sendable {
    /// Why Seed Box can't manage mods, or nil when it can.
    var folderProblem: String?
    var selectedSetName: String?
    var warningsCount: Int
    var errorsCount: Int
    var updatesCount: Int
    var hasLastSessionIssues: Bool
    var checksForUpdates: Bool
    var canOpenProblems: Bool
    var canOpenRestoreHistory: Bool

    var canManageMods: Bool { folderProblem == nil }
    var hasWarnings: Bool { warningsCount > 0 }
    var hasErrors: Bool { errorsCount > 0 }
    var hasUpdates: Bool { updatesCount > 0 }

    static func make(from state: ModManagerState) -> MenuBarStatus {
        let context = ModFilterContext(
            state: state,
            dependencyGraph: ModDependencyGraph(mods: state.mods)
        )
        return MenuBarStatus(
            folderProblem: folderProblem(for: state.readiness),
            selectedSetName: state.modSetSelection.selectedSet?.name,
            warningsCount: ModFilterEngine.count(for: .warnings, context: context),
            errorsCount: ModFilterEngine.count(for: .errors, context: context),
            updatesCount: updatesCount(in: state, context: context),
            hasLastSessionIssues: !state.lastSessionIssues.isEmpty,
            checksForUpdates: state.checksForModUpdates,
            canOpenProblems: state.hasProblems,
            canOpenRestoreHistory: state.hasArchivedMods
        )
    }

    private static func folderProblem(for readiness: ModManagerReadiness) -> String? {
        readiness == .needsFolderAccess
            ? AppStrings.MenuBar.noFolder
            : readiness.managementBlockedMessage
    }

    private static func updatesCount(
        in state: ModManagerState,
        context: ModFilterContext
    ) -> Int {
        guard state.checksForModUpdates else {
            return 0
        }
        var count = context.availableUpdateModIDs.count
        if state.smapiUpdate != nil {
            count += 1
        }
        return count
    }
}
