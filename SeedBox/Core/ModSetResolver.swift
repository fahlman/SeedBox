import Foundation

struct ResolvedModSet: Equatable, Sendable {
    var set: ModSet
    var disabledFolderTokens: Set<String>

    /// Disabled tokens contributed purely by inherited ancestors, before this
    /// set's own choices were layered on top. Useful for distinguishing
    /// inherited state from this set's own overrides.
    var inheritedDisabledTokens: Set<String>

    /// Ancestor set IDs that were actually applied beneath this set, ordered
    /// root → nearest parent. Empty when the set has no usable parent.
    var appliedAncestorIDs: [String]

    /// True when the set declared a `parentID` that could not be found among
    /// the known sets (deleted or missing parent).
    var hasMissingParent: Bool

    /// True when following the parent chain encountered a cycle, which was
    /// broken so resolution stays finite and deterministic.
    var hasInheritanceCycle: Bool

    init(
        set: ModSet,
        disabledFolderTokens: Set<String>,
        inheritedDisabledTokens: Set<String> = [],
        appliedAncestorIDs: [String] = [],
        hasMissingParent: Bool = false,
        hasInheritanceCycle: Bool = false
    ) {
        self.set = set
        self.disabledFolderTokens = disabledFolderTokens
        self.inheritedDisabledTokens = inheritedDisabledTokens
        self.appliedAncestorIDs = appliedAncestorIDs
        self.hasMissingParent = hasMissingParent
        self.hasInheritanceCycle = hasInheritanceCycle
    }

    /// Whether this set actually inherited from one or more ancestors.
    var isInherited: Bool {
        !appliedAncestorIDs.isEmpty
    }

    func isEnabled(_ mod: ModInfo) -> Bool {
        !disabledFolderTokens.contains(mod.enabledFolderName.normalizedFolderToken)
    }

    /// Whether the given mod's resolved state came from an ancestor rather than
    /// this set's own choices.
    func isInheritedState(for mod: ModInfo) -> Bool {
        let token = mod.enabledFolderName.normalizedFolderToken
        let ownDisabled = set.disabledFolderTokens.contains(token)
        let ownEnabled = set.enabledFolderTokens.contains(token)
        return !ownDisabled && !ownEnabled && inheritedDisabledTokens.contains(token)
    }

    /// Whether this set explicitly overrode the inherited state for the mod
    /// (re-enabled something a parent disabled, or vice versa).
    func overridesInheritedState(for mod: ModInfo) -> Bool {
        let token = mod.enabledFolderName.normalizedFolderToken
        let inheritedDisabled = inheritedDisabledTokens.contains(token)
        let resolvedDisabled = disabledFolderTokens.contains(token)
        let touchedByOwnChoice = set.disabledFolderTokens.contains(token)
            || set.enabledFolderTokens.contains(token)
        return touchedByOwnChoice && inheritedDisabled != resolvedDisabled
    }
}

enum ModSetResolver {
    /// Resolves a single set in isolation, ignoring any declared parent.
    ///
    /// Used where a set's own choices are all that matter and no parent
    /// context is available. To resolve inheritance, use ``resolve(_:in:)``.
    static func resolve(_ set: ModSet) -> ResolvedModSet {
        ResolvedModSet(
            set: set,
            disabledFolderTokens: set.disabledFolderTokens
        )
    }

    /// Resolves a set against the full collection of known sets, applying its
    /// inheritance chain.
    ///
    /// Resolution walks from the set up through its ancestors, then applies
    /// each set's choices from root to leaf: tokens a set disables are added,
    /// tokens it explicitly enables are removed, so leaf-most choices win.
    ///
    /// - Cycles are broken: each set is applied at most once, and the result
    ///   is flagged via `hasInheritanceCycle`.
    /// - A `parentID` that is not present in `allSets` ends the chain and is
    ///   flagged via `hasMissingParent`.
    static func resolve(_ set: ModSet, in allSets: [ModSet]) -> ResolvedModSet {
        let resolvedChain = orderedChain(for: set, in: allSets)
        let chain = resolvedChain.chain

        var disabled: Set<String> = []
        var inheritedDisabled: Set<String> = []
        for (index, node) in chain.enumerated() {
            if index == chain.count - 1 {
                inheritedDisabled = disabled
            }
            disabled.formUnion(node.disabledFolderTokens)
            disabled.subtract(node.enabledFolderTokens)
        }

        return ResolvedModSet(
            set: set,
            disabledFolderTokens: disabled,
            inheritedDisabledTokens: inheritedDisabled,
            appliedAncestorIDs: chain.dropLast().map(\.id),
            hasMissingParent: resolvedChain.hasMissingParent,
            hasInheritanceCycle: resolvedChain.hasCycle
        )
    }

    /// The fully resolved disabled folder names for a set, canonicalized and
    /// sorted. Unlike the token set, this preserves human-readable folder names
    /// (preferring leaf-most), which the export format needs.
    static func resolvedDisabledFolderNames(for set: ModSet, in allSets: [ModSet]) -> [String] {
        let chain = orderedChain(for: set, in: allSets).chain

        // token -> canonical name, plus whether the token is currently disabled.
        var nameByToken: [String: String] = [:]
        var disabledTokens: Set<String> = []
        for node in chain {
            for name in node.disabledFolderNames {
                let canonical = name.trimmingPrefix(Character("."))
                let token = canonical.normalizedFolderToken
                guard !token.isEmpty else { continue }
                nameByToken[token] = canonical
                disabledTokens.insert(token)
            }
            for name in node.enabledFolderNames {
                let token = name.normalizedFolderToken
                disabledTokens.remove(token)
            }
        }

        return disabledTokens
            .compactMap { nameByToken[$0] }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Walks a set's parent chain, returning the sets ordered root → leaf with
    /// cycles broken and a missing parent flagged. Each set appears at most once.
    private static func orderedChain(
        for set: ModSet,
        in allSets: [ModSet]
    ) -> (chain: [ModSet], hasMissingParent: Bool, hasCycle: Bool) {
        let lookup = Dictionary(
            allSets.map { ($0.id, $0) },
            uniquingKeysWith: { existing, _ in existing }
        )

        var chain: [ModSet] = []
        var visited: Set<String> = []
        var hasMissingParent = false
        var hasCycle = false

        var current: ModSet? = lookup[set.id] ?? set
        while let node = current {
            if visited.contains(node.id) {
                hasCycle = true
                break
            }
            visited.insert(node.id)
            chain.append(node)

            guard let parentID = node.parentID else {
                break
            }
            guard let parent = lookup[parentID] else {
                hasMissingParent = true
                break
            }
            current = parent
        }

        // chain is leaf → root; reverse so root choices apply first.
        chain.reverse()
        return (chain, hasMissingParent, hasCycle)
    }

    static func isEnabled(_ mod: ModInfo, applying set: ModSet) -> Bool {
        resolve(set).isEnabled(mod)
    }

    static func isEnabled(_ mod: ModInfo, applying set: ModSet, in allSets: [ModSet]) -> Bool {
        resolve(set, in: allSets).isEnabled(mod)
    }

    /// The ancestor chain for a set, ordered nearest parent → root.
    ///
    /// Stops at a missing parent and breaks cycles, so the returned IDs are
    /// always finite and free of repeats.
    static func ancestorIDs(of set: ModSet, in allSets: [ModSet]) -> [String] {
        let lookup = Dictionary(
            allSets.map { ($0.id, $0) },
            uniquingKeysWith: { existing, _ in existing }
        )

        var ancestors: [String] = []
        var visited: Set<String> = [set.id]
        var parentID = set.parentID
        while let id = parentID, let parent = lookup[id], !visited.contains(id) {
            ancestors.append(id)
            visited.insert(id)
            parentID = parent.parentID
        }
        return ancestors
    }

    /// Whether assigning `parentID` to the set identified by `childID` would
    /// create an inheritance cycle.
    ///
    /// A set may not inherit from itself or from any of its own descendants.
    static func wouldCreateCycle(
        assigning parentID: String,
        to childID: String,
        in allSets: [ModSet]
    ) -> Bool {
        if parentID == childID {
            return true
        }
        guard let proposedParent = allSets.first(where: { $0.id == parentID }) else {
            return false
        }
        // The assignment is a cycle iff the child is already an ancestor of the
        // proposed parent.
        return ancestorIDs(of: proposedParent, in: allSets).contains(childID)
    }

    /// The sets that can serve as a base for the set identified by `setID`, or
    /// for a new set when it is nil: every set except itself and any that
    /// already inherits from it.
    static func availableBaseSets(for setID: String?, in allSets: [ModSet]) -> [ModSet] {
        guard let setID else {
            return allSets
        }
        return allSets.filter {
            !wouldCreateCycle(assigning: $0.id, to: setID, in: allSets)
        }
    }

    /// Gives `set` another base, or none when `parentID` is nil, while every
    /// installed mod stays on or off as `set` already resolves it.
    ///
    /// Only the stored differences from the base change, so an applied set keeps
    /// matching the Mods folder and sets that inherit from it don't shift. A
    /// folder that isn't installed also stays off if `set` had it off, or on if
    /// `set` turned it on itself. Otherwise it follows the new base.
    static func changingBase(
        of set: ModSet,
        to parentID: String?,
        installedFolderNames: [String],
        in allSets: [ModSet]
    ) -> ModSet {
        let disabledFolderNames = resolvedDisabledFolderNames(for: set, in: allSets)
        var rebasedSet = set
        rebasedSet.parentID = parentID
        return storing(
            disabledFolderNames: disabledFolderNames,
            knownFolderNames: installedFolderNames + set.enabledFolderNames,
            in: rebasedSet,
            allSets: allSets
        )
    }

    /// Records in `set` the mods that were added, turned on, or turned off
    /// between two scans. Every other folder keeps the choice `set` has for it,
    /// whether or not it is installed and whether or not `set` is applied.
    static func recordingChanges(
        from previousMods: [ModInfo],
        to mods: [ModInfo],
        in set: ModSet,
        allSets: [ModSet]
    ) -> ModSet {
        func isEnabledByFolderName(_ mods: [ModInfo]) -> [String: Bool] {
            // Two copies of a mod share a folder name when one of them is off.
            Dictionary(
                mods.map { ($0.enabledFolderName, $0.isEnabled) },
                uniquingKeysWith: { $0 && $1 }
            )
        }

        let previousStates = isEnabledByFolderName(previousMods)
        let changes = isEnabledByFolderName(mods).filter { previousStates[$0.key] != $0.value }
        let changedTokens = Set(changes.keys.map(\.normalizedFolderToken))
        func isUnchanged(_ folderName: String) -> Bool {
            !changedTokens.contains(folderName.normalizedFolderToken)
        }
        return storing(
            disabledFolderNames: set.disabledFolderNames.filter(isUnchanged)
                + changes.filter { !$0.value }.keys,
            knownFolderNames: set.enabledFolderNames.filter(isUnchanged)
                + changes.keys,
            in: set,
            allSets: allSets
        )
    }

    /// Records a full on/off state in `set`. A set with a base stores only its
    /// differences from the resolved base; any other set stores the whole
    /// disabled list.
    ///
    /// `knownFolderNames` are the folders the state covers. A folder outside it
    /// that the base disables stays inherited instead of being re-enabled.
    ///
    /// A base can be missing for a while, when its file can't be read. What it
    /// turns off isn't known then, so the set keeps the whole state itself.
    static func storing(
        disabledFolderNames: [String],
        knownFolderNames: [String],
        in set: ModSet,
        allSets: [ModSet]
    ) -> ModSet {
        var storedSet = set
        guard let parentID = set.parentID else {
            storedSet.disabledFolderNames = disabledFolderNames
            storedSet.enabledFolderNames = []
            return storedSet
        }

        let disabledTokens = Set(disabledFolderNames.map(\.normalizedFolderToken))
        let parent = allSets.first { $0.id == parentID }.map { resolve($0, in: allSets) }
        guard let parent, !parent.hasMissingParent else {
            storedSet.disabledFolderNames = disabledFolderNames
            storedSet.enabledFolderNames = knownFolderNames.filter {
                !disabledTokens.contains($0.normalizedFolderToken)
            }
            return storedSet
        }

        let parentDisabledTokens = parent.disabledFolderTokens
        storedSet.disabledFolderNames = disabledFolderNames.filter {
            !parentDisabledTokens.contains($0.normalizedFolderToken)
        }
        storedSet.enabledFolderNames = knownFolderNames.filter {
            let token = $0.normalizedFolderToken
            return parentDisabledTokens.contains(token) && !disabledTokens.contains(token)
        }
        return storedSet
    }

    /// Whether the installed mods are on and off exactly as `set` has them.
    /// Choices for folders that aren't installed don't count either way.
    static func matches(_ set: ModSet, mods: [ModInfo], in allSets: [ModSet]) -> Bool {
        let installedTokens = Set(mods.map(\.enabledFolderName.normalizedFolderToken))
        let disabledTokens = Set(
            mods.filter { !$0.isEnabled }.map(\.enabledFolderName.normalizedFolderToken)
        )
        return resolve(set, in: allSets).disabledFolderTokens
            .intersection(installedTokens) == disabledTokens
    }

    /// The other sets that directly declare `parentID` as their parent.
    static func sets(directlyInheritingFrom parentID: String, in allSets: [ModSet]) -> [ModSet] {
        allSets.filter { $0.parentID == parentID && $0.id != parentID }
    }

    /// The sets that use `base` as their base, changed so that `base` can be
    /// deleted while they keep the same mods on and off. They move to the base
    /// that `base` itself has, or to none.
    static func movingDependents(
        off base: ModSet,
        installedFolderNames: [String],
        in allSets: [ModSet]
    ) -> [ModSet] {
        sets(directlyInheritingFrom: base.id, in: allSets).map { dependent in
            changingBase(
                of: dependent,
                to: baseID(replacing: base, for: dependent, in: allSets),
                // Folders that `base` turned on stay on, even if they aren't
                // installed and the next base has them off.
                installedFolderNames: installedFolderNames + base.enabledFolderNames,
                in: allSets
            )
        }
    }

    /// Reverses `movingDependents` once `base` is back in `allSets`.
    ///
    /// `dependents` are the sets as they were before `base` was deleted. Each
    /// keeps the mods it has on and off now, so a choice made since then isn't
    /// lost. A set that is gone or has been given another base is left out.
    static func movingDependents(
        _ dependents: [ModSet],
        backTo base: ModSet,
        installedFolderNames: [String],
        in allSets: [ModSet]
    ) -> [ModSet] {
        dependents.compactMap { dependent in
            guard let currentSet = allSets.first(where: { $0.id == dependent.id }),
                  currentSet.parentID == baseID(replacing: base, for: currentSet, in: allSets),
                  !wouldCreateCycle(assigning: base.id, to: currentSet.id, in: allSets)
            else {
                return nil
            }
            return changingBase(
                of: currentSet,
                to: base.id,
                installedFolderNames: installedFolderNames + dependent.enabledFolderNames,
                in: allSets
            )
        }
    }

    /// The base that `set` gets when `base` is deleted from under it.
    private static func baseID(
        replacing base: ModSet,
        for set: ModSet,
        in allSets: [ModSet]
    ) -> String? {
        availableBaseSets(for: set.id, in: allSets).first { $0.id == base.parentID }?.id
    }
}
