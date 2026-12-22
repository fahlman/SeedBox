import SwiftUI

struct ModDependencyConfirmationFactory {
    static func applying(
        set: ModSet,
        in allSets: [ModSet],
        dependencyGraph: ModDependencyGraph
    ) -> DependencyConfirmation? {
        let issues = dependencyGraph.issues(applying: set, in: allSets)
        guard !issues.isEmpty else {
            return nil
        }

        return DependencyConfirmation(
            title: AppStrings.Alerts.unresolvedRequiredDependencies,
            message: modSetDependencyWarningMessage(set: set, issues: issues),
            confirmTitle: AppStrings.Alerts.applyAnyway,
            confirmRole: nil,
            action: .selectModSet(set.id)
        )
    }

    static func enabling(
        _ mods: [ModInfo],
        dependencyGraph: ModDependencyGraph
    ) -> DependencyConfirmation? {
        let issues = dependencyGraph.requiredIssuesIfEnabled(mods)
        guard !issues.isEmpty else {
            return nil
        }

        let repairMods = dependencyGraph.disabledModsSatisfying(issues)
        let canRepairAllIssues = repairMods.count == issues.count
        return DependencyConfirmation(
            title: AppStrings.Alerts.missingRequiredDependencies,
            message: enableDependencyWarningMessage(mods: mods, issues: issues),
            confirmTitle: AppStrings.Alerts.enableAnyway,
            confirmRole: nil,
            action: .setMods(mods, enabled: true),
            repairTitle: canRepairAllIssues ? AppStrings.Alerts.enableRequiredDependencies : nil,
            repairRole: nil,
            repairAction: canRepairAllIssues ? .setMods(repairMods + mods, enabled: true) : nil
        )
    }

    static func disabling(
        _ mods: [ModInfo],
        dependencyGraph: ModDependencyGraph
    ) -> DependencyConfirmation? {
        let dependents = dependencyGraph.enabledDependentsIfDisabled(mods)
        guard !dependents.isEmpty else {
            return nil
        }

        return DependencyConfirmation(
            title: AppStrings.Alerts.requiredByEnabledMods,
            message: disableDependencyWarningMessage(mods: mods, dependents: dependents),
            confirmTitle: AppStrings.Alerts.disableAnyway,
            confirmRole: .destructive,
            action: .setMods(mods, enabled: false),
            repairTitle: AppStrings.Alerts.disableDependentMods,
            repairRole: .destructive,
            repairAction: .setMods(dependents + mods, enabled: false)
        )
    }

    private static func enableDependencyWarningMessage(
        mods: [ModInfo],
        issues: [ModDependencyResolution]
    ) -> String {
        let reasons = shortList(issues.map(\.summaryText))
        guard let mod = mods.first, mods.count == 1 else {
            return AppStrings.Dependency.enableSelectedWarning(reasons: reasons)
        }
        return AppStrings.Dependency.enableWarning(modName: mod.displayName, reasons: reasons)
    }

    private static func disableDependencyWarningMessage(
        mods: [ModInfo],
        dependents: [ModInfo]
    ) -> String {
        guard let mod = mods.first, mods.count == 1 else {
            return AppStrings.Dependency.disableSelectedWarning(
                dependents: shortList(dependents.map(\.displayName))
            )
        }
        return AppStrings.Dependency.disableWarning(
            modName: mod.displayName,
            dependentSummary: AppStrings.Dependency.formattedList(dependents.map(\.displayName)),
            dependentCount: dependents.count
        )
    }

    /// One line each, and few enough that the buttons stay on the screen.
    private static func shortList(_ lines: [String]) -> String {
        let limit = 10
        return (lines.prefix(limit) + (lines.count > limit ? ["…"] : [])).joined(separator: "\n")
    }

    private static func modSetDependencyWarningMessage(
        set: ModSet,
        issues: [ModDependencyIssue]
    ) -> String {
        if let issue = issues.first, issues.count == 1 {
            return AppStrings.Dependency.singleModSetIssue(
                setName: set.name,
                modName: issue.modName,
                dependencySummary: issue.dependencySummaryText
            )
        }

        let examples = issues
            .prefix(3)
            .map { issue in
                "\(issue.modName): \(issue.dependencySummaryText)"
            }
            .joined(separator: "\n")

        return AppStrings.Dependency.multipleModSetIssues(
            setName: set.name,
            issueCount: issues.count,
            examples: examples
        )
    }
}
