import Foundation

enum ModDependencyRequirementKind: Equatable, Sendable {
    case contentPackFor
    case requiredDependency
    case optionalDependency

    var isRequired: Bool {
        switch self {
        case .contentPackFor, .requiredDependency:
            return true
        case .optionalDependency:
            return false
        }
    }
}

struct ModDependencyRequirement: Equatable, Sendable {
    var uniqueID: String
    var minimumVersion: String?
    var kind: ModDependencyRequirementKind

    var normalizedUniqueID: String {
        uniqueID.normalizedDependencyID
    }
}

enum ModDependencyProblem: Equatable, Sendable {
    case missing
    case disabled
    case versionTooOld
}

struct ModDependencyResolution: Equatable, Sendable {
    var requirement: ModDependencyRequirement
    var problem: ModDependencyProblem
    var matchedModID: String?
    var matchedModName: String?
    var matchedModVersion: String?

    var displayName: String {
        matchedModName ?? requirement.uniqueID
    }

    var searchText: String {
        [
            requirement.uniqueID,
            requirement.minimumVersion ?? "",
            matchedModName ?? "",
            matchedModVersion ?? "",
            problem.searchText
        ]
        .joined(separator: " ")
    }

    var summaryText: String {
        switch problem {
        case .missing:
            if let minimumVersion = requirement.minimumVersion {
                return AppStrings.Dependency.missing(displayName: displayName, minimumVersion: minimumVersion)
            }
            return AppStrings.Dependency.missing(displayName: displayName)
        case .disabled:
            if let minimumVersion = requirement.minimumVersion {
                return AppStrings.Dependency.disabled(displayName: displayName, minimumVersion: minimumVersion)
            }
            return AppStrings.Dependency.disabled(displayName: displayName)
        case .versionTooOld:
            guard let minimumVersion = requirement.minimumVersion else {
                return AppStrings.Dependency.tooOld(displayName: displayName)
            }
            let installedVersion = matchedModVersion ?? AppStrings.Mods.unknownVersion
            return AppStrings.Dependency.tooOld(
                displayName: displayName,
                installedVersion: installedVersion,
                minimumVersion: minimumVersion
            )
        }
    }
}

struct ModDependencyIssue: Equatable, Sendable {
    var modName: String
    var unsatisfiedRequirements: [ModDependencyResolution]

    var missingRequiredDependencyIDs: [String] {
        unsatisfiedRequirements.map(\.requirement.uniqueID)
    }

    var dependencySummaryText: String {
        unsatisfiedRequirements.map(\.summaryText).joined(separator: ", ")
    }
}

enum ModDependencyStatusState: Equatable, Sendable {
    case satisfied
    case missing
    case disabled
    case versionTooOld
}

struct ModDependencyStatus: Identifiable, Equatable, Sendable {
    var id: String { requirement.normalizedUniqueID }
    var requirement: ModDependencyRequirement
    var state: ModDependencyStatusState
    var displayName: String
    var matchedModID: String?
    var matchedModVersion: String?

    var isRequired: Bool {
        requirement.kind.isRequired
    }

    var minimumVersionText: String? {
        requirement.minimumVersion?.trimmedNonEmpty
    }
}

struct ModDependencyGraph: Sendable {
    private var mods: [ModInfo]
    /// Every installed copy of each mod.
    private var copiesByUniqueID: [String: [ModInfo]]

    init(mods: [ModInfo]) {
        self.mods = mods

        var copiesByUniqueID: [String: [ModInfo]] = [:]
        for mod in mods {
            guard let uniqueID = mod.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID else {
                continue
            }

            copiesByUniqueID[uniqueID, default: []].append(mod)
        }
        self.copiesByUniqueID = copiesByUniqueID
    }

    func resolvedMods() -> [ModInfo] {
        let enabledModIDs = Set(mods.filter(\.isEnabled).map(\.id))

        return mods.map { mod in
            var resolvedMod = mod
            guard mod.isEnabled else {
                resolvedMod.missingRequiredDependencies = []
                resolvedMod.missingOptionalDependencies = []
                return resolvedMod
            }

            resolvedMod.missingRequiredDependencies = unsatisfiedRequirements(
                mod.requiredDependencyRequirements,
                for: mod,
                enabledModIDs: enabledModIDs
            )
            resolvedMod.missingOptionalDependencies = unsatisfiedRequirements(
                mod.optionalDependencyRequirements,
                for: mod,
                enabledModIDs: enabledModIDs
            )
            return resolvedMod
        }
    }

    /// What would keep `mod` from loading once it is on: problems with the mods
    /// it requires, and with the ones they require in turn. The game skips a mod
    /// when a mod it requires was skipped.
    func requiredIssuesIfEnabled(_ mod: ModInfo) -> [ModDependencyResolution] {
        var enabledModIDs = Set(mods.filter(\.isEnabled).map(\.id))
        enabledModIDs.insert(mod.id)
        var issues: [ModDependencyResolution] = []

        let requiredMods = chain(from: [mod]) { mod in
            mod.requiredDependencyRequirements.compactMap {
                installedMod(for: $0, enabledModIDs: enabledModIDs)
            }
        }
        for requiredMod in requiredMods {
            for issue in unsatisfiedRequirements(
                requiredMod.requiredDependencyRequirements,
                for: requiredMod,
                enabledModIDs: enabledModIDs
            ) {
                let knownIndex = issues.firstIndex {
                    $0.requirement.normalizedUniqueID == issue.requirement.normalizedUniqueID
                }
                if let knownIndex {
                    // Turning a mod on doesn't help a second mod that needs a
                    // newer version of it.
                    if issues[knownIndex].problem == .disabled {
                        issues[knownIndex] = issue
                    }
                } else {
                    issues.append(issue)
                }
            }
        }
        return issues
    }

    /// The enabled mods that stop loading once `mod` is off, including those
    /// that need it only through another mod.
    func enabledDependentsIfDisabled(_ mod: ModInfo) -> [ModInfo] {
        Array(
            chain(from: [mod]) { dependents(of: $0).filter(\.isEnabled) }
                .dropFirst()
        )
    }

    /// `testedMods` and the mods they need to load, directly or through another
    /// mod. A tested copy of a needed mod comes first, then the copy that was in
    /// use, so a test doesn't bring in a copy the game wasn't using.
    func withRequiredMods(_ testedMods: [ModInfo], modIDsInUse: Set<ModInfo.ID>) -> [ModInfo] {
        let testedModIDs = Set(testedMods.map(\.id))
        return chain(from: testedMods) { mod in
            mod.requiredDependencyRequirements.compactMap { requirement in
                let copies = copiesByUniqueID[requirement.normalizedUniqueID] ?? []
                let isTested = copies.contains { testedModIDs.contains($0.id) }
                return installedMod(
                    for: requirement,
                    enabledModIDs: isTested ? testedModIDs : modIDsInUse
                )
            }
        }
    }

    /// `mods`, then every mod reached from them through `next`, nearest first
    /// and each once, so mods that require each other don't loop.
    private func chain(from mods: [ModInfo], following next: (ModInfo) -> [ModInfo]) -> [ModInfo] {
        var chain = mods
        var seenModIDs = Set(mods.map(\.id))
        var index = 0
        while index < chain.count {
            chain += next(chain[index]).filter { seenModIDs.insert($0.id).inserted }
            index += 1
        }
        return chain
    }

    /// The installed copy that decides whether `requirement` is met. The game
    /// ignores copies that are off, so a copy that is on goes first, and then
    /// one that is new enough.
    private func installedMod(
        for requirement: ModDependencyRequirement,
        enabledModIDs: Set<ModInfo.ID>
    ) -> ModInfo? {
        let copies = copiesByUniqueID[requirement.normalizedUniqueID] ?? []
        func isEnabled(_ mod: ModInfo) -> Bool {
            enabledModIDs.contains(mod.id)
        }
        func isNewEnough(_ mod: ModInfo) -> Bool {
            ModVersionComparator.version(
                mod.manifest?.version?.trimmedNonEmpty,
                satisfiesMinimum: requirement.minimumVersion
            )
        }
        return copies.first { isEnabled($0) && isNewEnough($0) }
            ?? copies.first(where: isEnabled)
            ?? copies.first(where: isNewEnough)
            ?? copies.first
    }

    func dependents(of mod: ModInfo) -> [ModInfo] {
        guard let uniqueID = mod.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID else {
            return []
        }

        return mods
            .filter { candidate in
                candidate.id != mod.id
                    && candidate.requiredDependencyRequirements.contains { requirement in
                        requirement.normalizedUniqueID == uniqueID
                    }
            }
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    func dependencyStatuses(for mod: ModInfo) -> [ModDependencyStatus] {
        let enabledModIDs = Set(mods.filter(\.isEnabled).map(\.id))
        let ownUniqueID = mod.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID

        return mod.dependencyRequirements.compactMap { requirement in
            let normalizedID = requirement.normalizedUniqueID
            guard !normalizedID.isEmpty, normalizedID != ownUniqueID else {
                return nil
            }

            guard let installedMod = self.installedMod(for: requirement, enabledModIDs: enabledModIDs) else {
                return ModDependencyStatus(
                    requirement: requirement,
                    state: .missing,
                    displayName: requirement.uniqueID,
                    matchedModID: nil,
                    matchedModVersion: nil
                )
            }

            let installedVersion = installedMod.manifest?.version?.trimmedNonEmpty
            let state: ModDependencyStatusState
            if !ModVersionComparator.version(installedVersion, satisfiesMinimum: requirement.minimumVersion) {
                state = .versionTooOld
            } else if !enabledModIDs.contains(installedMod.id) {
                state = .disabled
            } else {
                state = .satisfied
            }

            return ModDependencyStatus(
                requirement: requirement,
                state: state,
                displayName: installedMod.displayName,
                matchedModID: installedMod.id,
                matchedModVersion: installedVersion
            )
        }
        .sorted { lhs, rhs in
            switch (lhs.isRequired, rhs.isRequired) {
            case (true, false):
                return true
            case (false, true):
                return false
            default:
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
        }
    }

    func issues(applying set: ModSet) -> [ModDependencyIssue] {
        issues(applying: ModSetResolver.resolve(set))
    }

    func issues(applying set: ModSet, in allSets: [ModSet]) -> [ModDependencyIssue] {
        issues(applying: ModSetResolver.resolve(set, in: allSets))
    }

    func issues(applying resolvedSet: ResolvedModSet) -> [ModDependencyIssue] {
        let enabledModIDs = Set(mods.filter(resolvedSet.isEnabled).map(\.id))

        return mods
            .filter(resolvedSet.isEnabled)
            .compactMap { mod in
                let issues = unsatisfiedRequirements(
                    mod.requiredDependencyRequirements,
                    for: mod,
                    enabledModIDs: enabledModIDs
                )
                guard !issues.isEmpty else {
                    return nil
                }

                return ModDependencyIssue(
                    modName: mod.displayName,
                    unsatisfiedRequirements: issues
                )
            }
            .sorted { lhs, rhs in
                lhs.modName.localizedCaseInsensitiveCompare(rhs.modName) == .orderedAscending
            }
    }

    func disabledModsSatisfying(_ issues: [ModDependencyResolution]) -> [ModInfo] {
        let modIDs = Set(
            issues.compactMap { issue in
                issue.problem == .disabled ? issue.matchedModID : nil
            }
        )

        return mods
            .filter { modIDs.contains($0.id) }
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    func dependencySearchValues(for mod: ModInfo) -> [String] {
        let requirements = mod.dependencyRequirements.flatMap { requirement -> [String] in
            var values = [
                requirement.uniqueID,
                dependencyDisplayName(for: requirement)
            ]
            if let minimumVersion = requirement.minimumVersion {
                values.append(minimumVersion)
            }
            return values
        }
        let issues = (mod.missingRequiredDependencies + mod.missingOptionalDependencies).flatMap { issue in
            [
                issue.displayName,
                issue.requirement.uniqueID,
                issue.summaryText,
                issue.problem.searchText
            ]
        }

        return requirements + issues
    }

    private func dependencyDisplayName(for requirement: ModDependencyRequirement) -> String {
        copiesByUniqueID[requirement.normalizedUniqueID]?.first?.displayName ?? requirement.uniqueID
    }

    private func unsatisfiedRequirements(
        _ requirements: [ModDependencyRequirement],
        for mod: ModInfo? = nil,
        enabledModIDs: Set<String>
    ) -> [ModDependencyResolution] {
        let ownUniqueID = mod?.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID

        return requirements.compactMap { requirement in
            let normalizedID = requirement.normalizedUniqueID
            guard !normalizedID.isEmpty, normalizedID != ownUniqueID else {
                return nil
            }

            guard let installedMod = self.installedMod(for: requirement, enabledModIDs: enabledModIDs) else {
                return ModDependencyResolution(
                    requirement: requirement,
                    problem: .missing,
                    matchedModID: nil,
                    matchedModName: nil,
                    matchedModVersion: nil
                )
            }

            let installedVersion = installedMod.manifest?.version?.trimmedNonEmpty
            guard ModVersionComparator.version(
                installedVersion,
                satisfiesMinimum: requirement.minimumVersion
            ) else {
                return ModDependencyResolution(
                    requirement: requirement,
                    problem: .versionTooOld,
                    matchedModID: installedMod.id,
                    matchedModName: installedMod.displayName,
                    matchedModVersion: installedVersion
                )
            }

            guard enabledModIDs.contains(installedMod.id) else {
                return ModDependencyResolution(
                    requirement: requirement,
                    problem: .disabled,
                    matchedModID: installedMod.id,
                    matchedModName: installedMod.displayName,
                    matchedModVersion: installedVersion
                )
            }

            return nil
        }
    }

}

private extension ModDependencyProblem {
    var searchText: String {
        switch self {
        case .missing:
            return "missing"
        case .disabled:
            return "disabled"
        case .versionTooOld:
            return "outdated old version too old"
        }
    }
}
