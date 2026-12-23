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

    var id: String {
        selection.id
    }
}

enum ModLibrarySelection: Hashable, Sendable {
    case builtInSmart(SmartModSet)
    case userSmart(String)
    case modSet(String)

    static let smartPrefix = "smart:"
    static let userSmartPrefix = "userSmart:"
    static let modSetPrefix = "modSet:"
    static let initialID = modSetID(ModSetStore.defaultSetID)

    init(id: String) {
        if id.hasPrefix(Self.smartPrefix) {
            let rawValue = String(id.dropFirst(Self.smartPrefix.count))
            if rawValue == "problems" {
                self = .builtInSmart(.errors)
            } else {
                self = SmartModSet(rawValue: rawValue).map(Self.builtInSmart) ?? .builtInSmart(.allMods)
            }
        } else if id.hasPrefix(Self.userSmartPrefix) {
            self = .userSmart(String(id.dropFirst(Self.userSmartPrefix.count)))
        } else if id.hasPrefix(Self.modSetPrefix) {
            self = .modSet(String(id.dropFirst(Self.modSetPrefix.count)))
        } else if id.isEmpty {
            self = .modSet(ModSetStore.defaultSetID)
        } else {
            self = .modSet(id)
        }
    }

    var id: String {
        switch self {
        case .builtInSmart(let smartSet):
            return Self.smartID(smartSet)
        case .userSmart(let id):
            return Self.userSmartID(id)
        case .modSet(let id):
            return Self.modSetID(id)
        }
    }

    var selectedModSetID: String? {
        switch self {
        case .builtInSmart, .userSmart:
            return nil
        case .modSet(let id):
            return id
        }
    }

    var smartSet: SmartModSet? {
        switch self {
        case .builtInSmart(let smartSet):
            return smartSet
        case .userSmart, .modSet:
            return nil
        }
    }

    var userSmartModSetID: String? {
        switch self {
        case .userSmart(let id):
            return id
        case .builtInSmart, .modSet:
            return nil
        }
    }

    var isSmartModSet: Bool {
        smartSet != nil || userSmartModSetID != nil
    }

    func systemImage(in state: ModManagerState) -> String {
        switch self {
        case .builtInSmart(let smartSet):
            return smartSet.systemImage
        case .userSmart(let id):
            return userSmartModSet(withID: id, in: state)?.systemImageName
                ?? UserSmartModSet.defaultSystemImageName
        case .modSet:
            return "folder"
        }
    }

    static func smartID(_ smartSet: SmartModSet) -> String {
        "\(smartPrefix)\(smartSet.rawValue)"
    }

    static func userSmartID(_ id: String) -> String {
        "\(userSmartPrefix)\(id)"
    }

    static func modSetID(_ id: String) -> String {
        "\(modSetPrefix)\(id)"
    }

    /// What the window shows after it asked for another Mod Set. Nil when the set
    /// couldn't be applied: the window then stays where it was, because the set it
    /// shows is the one that later gets every change to a mod.
    static func itemID(afterSwitchingTo setID: ModSet.ID, in state: ModManagerState) -> String? {
        state.selectedModSetID == setID ? modSetID(setID) : nil
    }

    static func resolvedID(_ id: String, in state: ModManagerState) -> String {
        let selection = ModLibrarySelection(id: id)
        switch selection {
        case .builtInSmart:
            return selection.id
        case .userSmart(let id):
            if state.userSmartModSets.contains(where: { $0.id == id }) {
                return selection.id
            }
            return fallbackModSetID(in: state)
        case .modSet(let id):
            // An empty list means the sets haven't been read, which is so when a
            // window opens and while the Mods folder is missing. It doesn't mean
            // this one is gone.
            if state.modSets.isEmpty || state.modSets.contains(where: { $0.id == id }) {
                return selection.id
            }
            return fallbackModSetID(in: state)
        }
    }

    func title(in state: ModManagerState) -> String {
        switch self {
        case .builtInSmart(let smartSet):
            return smartSet.title
        case .userSmart(let id):
            return userSmartModSet(withID: id, in: state)?.name ?? AppStrings.App.name
        case .modSet(let id):
            return state.modSets.first { $0.id == id }?.name ?? AppStrings.App.name
        }
    }

    func item(in context: ModFilterContext) -> ModLibraryItem? {
        let state = context.state
        switch self {
        case .builtInSmart(let smartSet):
            return ModLibraryItem(
                selection: self,
                title: smartSet.title,
                systemImage: smartSet.systemImage,
                count: ModFilterEngine.count(for: smartSet, context: context),
                kind: .builtInSmartModSet,
                isUserEditable: false
            )
        case .userSmart(let id):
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
            ModLibrarySelection.builtInSmart(smartSet).item(in: context)
        }
    }

    static func userSmartItems(in context: ModFilterContext) -> [ModLibraryItem] {
        context.state.userSmartModSets.compactMap { smartModSet in
            ModLibrarySelection.userSmart(smartModSet.id).item(in: context)
        }
    }

    static func modSetItems(in context: ModFilterContext) -> [ModLibraryItem] {
        context.state.modSets.compactMap { modSet in
            ModLibrarySelection.modSet(modSet.id).item(in: context)
        }
    }

    private static func fallbackModSetID(in state: ModManagerState) -> String {
        let availableIDs = Set(state.modSets.map(\.id))
        if availableIDs.contains(state.selectedModSetID) {
            return modSetID(state.selectedModSetID)
        }
        if availableIDs.contains(ModSetStore.defaultSetID) {
            return modSetID(ModSetStore.defaultSetID)
        }
        if let firstSetID = state.modSets.first?.id {
            return modSetID(firstSetID)
        }
        return initialID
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
