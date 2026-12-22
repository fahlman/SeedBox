import Foundation

enum SmartModSet: String, CaseIterable, Identifiable, Sendable {
    case allMods
    case enabled
    case disabled
    case smapiMods
    case contentPatcherMods
    case updatesAvailable
    case errors
    case warnings
    case recentlyAdded
    case recentlyUpdated
    case recentlyDeleted

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .allMods:
            AppStrings.Library.allMods
        case .enabled:
            AppStrings.Library.enabled
        case .disabled:
            AppStrings.Library.disabled
        case .smapiMods:
            AppStrings.Library.smapiMods
        case .contentPatcherMods:
            AppStrings.Library.contentPatcherMods
        case .updatesAvailable:
            AppStrings.Library.updatesAvailable
        case .errors:
            AppStrings.Library.errors
        case .warnings:
            AppStrings.Library.warnings
        case .recentlyAdded:
            AppStrings.Library.recentlyAdded
        case .recentlyUpdated:
            AppStrings.Library.recentlyUpdated
        case .recentlyDeleted:
            AppStrings.Library.recentlyDeleted
        }
    }

    var systemImage: String {
        switch self {
        case .allMods:
            "shippingbox"
        case .enabled:
            "checkmark.circle"
        case .disabled:
            "slash.circle"
        case .smapiMods:
            "terminal"
        case .contentPatcherMods:
            "paintpalette"
        case .updatesAvailable:
            "arrow.up.circle"
        case .errors:
            "exclamationmark.octagon"
        case .warnings:
            "exclamationmark.triangle"
        case .recentlyAdded:
            "plus.circle"
        case .recentlyUpdated:
            "clock.arrow.circlepath"
        case .recentlyDeleted:
            "trash"
        }
    }

}

struct ModLibraryItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case builtInSmartModSet
        case userSmartModSet
        case modSet
    }

    var selection: ModLibrarySelection
    var title: String
    var systemImage: String
    var count: Int
    var kind: Kind
    var isUserEditable: Bool
    /// The name of the base set this Mod Set inherits from, or nil when the set
    /// is standalone. Drives the sidebar's inheritance indicator.
    var inheritsFromName: String? = nil

    var id: ModLibrarySelection {
        selection
    }
}

/// A built-in filter or a saved search. The window stores which one it shows,
/// because nothing else needs to know.
enum ModLibraryFilter: Hashable, Sendable {
    case builtInSmart(SmartModSet)
    case userSmart(String)
}

extension ModLibraryFilter: RawRepresentable {
    private static let smartPrefix = "smart:"
    private static let userSmartPrefix = "userSmart:"

    /// Lets the window reopen on the same filter.
    var rawValue: String {
        switch self {
        case .builtInSmart(let smartSet):
            Self.smartPrefix + smartSet.rawValue
        case .userSmart(let id):
            Self.userSmartPrefix + id
        }
    }

    init?(rawValue: String) {
        if rawValue.hasPrefix(Self.userSmartPrefix) {
            self = .userSmart(String(rawValue.dropFirst(Self.userSmartPrefix.count)))
        } else if rawValue.hasPrefix(Self.smartPrefix),
                  let smartSet = SmartModSet(rawValue: String(rawValue.dropFirst(Self.smartPrefix.count))) {
            self = .builtInSmart(smartSet)
        } else {
            return nil
        }
    }
}

/// What the window shows: a filter, or a Mod Set.
enum ModLibrarySelection: Hashable, Sendable {
    case filter(ModLibraryFilter)
    case modSet(String)

    /// The filter the window stores, or without one the selected Mod Set, which
    /// only the service stores.
    init(filter: ModLibraryFilter?, in state: ModManagerState) {
        switch filter {
        case .userSmart(let id)? where !state.userSmartModSets.contains(where: { $0.id == id }):
            self = .modSet(state.selectedModSetID)
        case let filter?:
            self = .filter(filter)
        case nil:
            self = .modSet(state.selectedModSetID)
        }
    }

    func systemImage(in state: ModManagerState) -> String {
        switch self {
        case .filter(.builtInSmart(let smartSet)):
            return smartSet.systemImage
        case .filter(.userSmart(let id)):
            return userSmartModSet(withID: id, in: state)?.systemImageName
                ?? UserSmartModSet.defaultSystemImageName
        case .modSet:
            return "folder"
        }
    }

    func title(in state: ModManagerState) -> String {
        switch self {
        case .filter(.builtInSmart(let smartSet)):
            return smartSet.title
        case .filter(.userSmart(let id)):
            return userSmartModSet(withID: id, in: state)?.name ?? AppStrings.App.name
        case .modSet(let id):
            return state.modSets.first { $0.id == id }?.name ?? AppStrings.App.name
        }
    }

    func item(in context: ModFilterContext) -> ModLibraryItem? {
        let state = context.state
        switch self {
        case .filter(.builtInSmart(let smartSet)):
            return ModLibraryItem(
                selection: self,
                title: smartSet.title,
                systemImage: smartSet.systemImage,
                count: ModFilterEngine.count(for: smartSet, context: context),
                kind: .builtInSmartModSet,
                isUserEditable: false
            )
        case .filter(.userSmart(let id)):
            guard let smartModSet = userSmartModSet(withID: id, in: state) else {
                return nil
            }
            return ModLibraryItem(
                selection: self,
                title: smartModSet.name,
                systemImage: smartModSet.systemImageName,
                count: ModFilterEngine.count(for: smartModSet, context: context),
                kind: .userSmartModSet,
                isUserEditable: true
            )
        case .modSet(let id):
            guard let modSet = state.modSets.first(where: { $0.id == id }) else {
                return nil
            }
            let baseName = modSet.parentID.flatMap { parentID in
                state.modSets.first { $0.id == parentID }?.name
            }
            return ModLibraryItem(
                selection: self,
                title: modSet.name,
                systemImage: "folder",
                count: Self.modCount(for: modSet, in: state),
                kind: .modSet,
                isUserEditable: modSet.isUserEditable,
                inheritsFromName: baseName
            )
        }
    }

    func includes(_ mod: ModInfo, context: ModFilterContext) -> Bool {
        ModFilterEngine.includes(mod, in: self, context: context)
    }

    static func recentlyDeletedArchivedMods(in state: ModManagerState) -> [ArchivedModInfo] {
        ModFilterEngine.recentlyDeletedArchivedMods(in: state)
    }

    static func builtInSmartItems(in context: ModFilterContext) -> [ModLibraryItem] {
        SmartModSet.allCases.compactMap { smartSet in
            ModLibrarySelection.filter(.builtInSmart(smartSet)).item(in: context)
        }
    }

    static func userSmartItems(in context: ModFilterContext) -> [ModLibraryItem] {
        context.state.userSmartModSets.compactMap { smartModSet in
            ModLibrarySelection.filter(.userSmart(smartModSet.id)).item(in: context)
        }
    }

    static func modSetItems(in context: ModFilterContext) -> [ModLibraryItem] {
        context.state.modSets.compactMap { modSet in
            ModLibrarySelection.modSet(modSet.id).item(in: context)
        }
    }

    private static func modCount(for set: ModSet, in state: ModManagerState) -> Int {
        let resolvedSet = ModSetResolver.resolve(set, in: state.modSets)
        return state.mods.filter { mod in
            resolvedSet.isEnabled(mod)
        }.count
    }

    private func userSmartModSet(withID id: String, in state: ModManagerState) -> UserSmartModSet? {
        state.userSmartModSets.first { $0.id == id }
    }
}
