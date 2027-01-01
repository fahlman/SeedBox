import Foundation

struct ModDuplicateGroup: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var detail: String
    var mods: [ModInfo]

    /// The copy to keep: highest version first, then enabled over disabled,
    /// then the alphabetically first folder for stability.
    var preferredCopy: ModInfo? {
        mods.max { lhs, rhs in
            let lhsVersion = lhs.manifest?.version?.trimmedNonEmpty
            let rhsVersion = rhs.manifest?.version?.trimmedNonEmpty
            switch (lhsVersion, rhsVersion) {
            case (nil, nil):
                break
            case (nil, .some):
                return true
            case (.some, nil):
                return false
            case (.some(let lhsVersion), .some(let rhsVersion)):
                switch ModVersionComparator.compare(lhsVersion, to: rhsVersion) {
                case .orderedAscending:
                    return true
                case .orderedDescending:
                    return false
                case .orderedSame:
                    break
                }
            }

            if lhs.isEnabled != rhs.isEnabled {
                return !lhs.isEnabled
            }

            return lhs.folderName.localizedCaseInsensitiveCompare(rhs.folderName) == .orderedDescending
        }
    }
}

struct ModSetDifference: Identifiable, Equatable, Sendable {
    enum Change: Equatable, Sendable {
        case enable
        case disable
    }

    var id: String { mod.id }
    var mod: ModInfo
    var change: Change
}

struct ModSetComparison: Identifiable, Equatable, Sendable {
    var id: String { modSet.id }
    var modSet: ModSet
    var differences: [ModSetDifference]

    var enableCount: Int {
        differences.filter { $0.change == .enable }.count
    }

    var disableCount: Int {
        differences.filter { $0.change == .disable }.count
    }

    var hasDifferences: Bool {
        !differences.isEmpty
    }
}

struct ModArchiveSummary: Equatable, Sendable {
    var archivedModCount: Int = 0
    var totalByteCount: Int64 = 0
    /// The earliest date the cleanup counts from. It is later than the archive
    /// date for a mod that an interrupted move left in the archive.
    var oldestArchiveDate: Date?
    var newestArchiveDate: Date?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalByteCount, countStyle: .file)
    }
}

struct InvalidModFolder: Identifiable, Equatable, Sendable {
    var id: String { url.path }
    var url: URL
    var folderName: String
    var reason: String
}

struct ModLibraryScanResult: Equatable, Sendable {
    var mods: [ModInfo]
    var invalidFolders: [InvalidModFolder]
    var interruptedMove: InterruptedMoveIssue?
}

/// A folder move that was interrupted and couldn't be undone.
struct InterruptedMoveIssue: Equatable, Sendable {
    var detail: String
    /// Whether the next scan tries to undo the move again.
    var willRetry: Bool
}

enum ModManagerInsights {
    static func duplicateGroups(in mods: [ModInfo]) -> [ModDuplicateGroup] {
        var groupsByKey: [String: [ModInfo]] = [:]
        var titlesByKey: [String: String] = [:]

        for mod in mods {
            let key: String
            let title: String
            if let uniqueID = mod.manifest?.uniqueID?.trimmedNonEmpty {
                key = "id:\(uniqueID.normalizedDependencyID)"
                title = uniqueID
            } else {
                key = "folder:\(mod.enabledFolderName.normalizedFolderToken)"
                title = mod.enabledFolderName
            }

            groupsByKey[key, default: []].append(mod)
            titlesByKey[key] = title
        }

        return groupsByKey.compactMap { key, groupedMods in
            guard groupedMods.count > 1 else {
                return nil
            }

            let sortedMods = groupedMods.sorted {
                $0.folderName.localizedCaseInsensitiveCompare($1.folderName) == .orderedAscending
            }
            let title = sortedMods.first?.displayName ?? titlesByKey[key] ?? AppStrings.Mods.unknown

            return ModDuplicateGroup(
                id: key,
                title: title,
                detail: titlesByKey[key] ?? title,
                mods: sortedMods
            )
        }
        .sorted { lhs, rhs in
            lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    static func comparison(
        for set: ModSet,
        currentMods: [ModInfo],
        in allSets: [ModSet] = []
    ) -> ModSetComparison {
        let resolvedSet = ModSetResolver.resolve(set, in: allSets)
        let differences = currentMods.compactMap { mod -> ModSetDifference? in
            let willBeEnabled = resolvedSet.isEnabled(mod)
            guard mod.isEnabled != willBeEnabled else {
                return nil
            }

            return ModSetDifference(
                mod: mod,
                change: willBeEnabled ? .enable : .disable
            )
        }
        .sorted { lhs, rhs in
            lhs.mod.displayName.localizedCaseInsensitiveCompare(rhs.mod.displayName) == .orderedAscending
        }

        return ModSetComparison(modSet: set, differences: differences)
    }
}
