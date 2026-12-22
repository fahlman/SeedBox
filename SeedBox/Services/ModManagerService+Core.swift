import Foundation

extension ModManagerService {
    func install(for state: ModManagerState) -> StardewInstall {
        folders.install(modsDirectoryPath: state.modsDirectoryPath)
    }

    func shouldEnableAddedMods(in state: ModManagerState) -> Bool {
        shouldEnableAddedMods(appliedModSetID: state.appliedModSetID)
    }

    func shouldEnableAddedMods(appliedModSetID: String?) -> Bool {
        switch appliedModSetID {
        case ModSetStore.defaultSetID, ModSetStore.noneSetID:
            false
        default:
            true
        }
    }

    /// Whether a mod that turned up in the Mods folder should be on. The applied
    /// set may already have it off, for example because the mod was only missing
    /// for a while.
    func shouldEnableAddedMod(
        _ mod: ModInfo,
        defaultShouldEnable: Bool,
        appliedModSetID: String?,
        in state: ModManagerState
    ) -> Bool {
        switch appliedModSetID {
        case ModSetStore.defaultSetID:
            SMAPIIdentifiers.isBundledMod(mod)
        case ModSetStore.noneSetID:
            false
        default:
            defaultShouldEnable && state.modSets
                .first { $0.id == appliedModSetID }
                .map { ModSetResolver.isEnabled(mod, applying: $0, in: state.modSets) } ?? true
        }
    }

    /// Whether the mods can be changed. If they can't, this notes why.
    ///
    /// Before the Mods folder is first read, and after a read failed, the state
    /// lists no mods. A Mod Set would then be made, changed, or applied as if none
    /// were installed, so this reads the folder first.
    func guardCanManageMods(in state: inout ModManagerState) -> Bool {
        if !state.hasLoadedMods {
            state = reconcileWithLastReadMods(from: state)
        }
        if let blockedMessage = state.readiness.managementBlockedMessage {
            recordFailure(blockedMessage, in: &state)
            return false
        }
        guard state.hasLoadedMods else {
            // Reading the folder has just noted why that failed.
            recordFailure(state.activityMessage, in: &state)
            return false
        }
        return true
    }

    func performWithFolderAccess<T>(
        state: inout ModManagerState,
        _ operation: () throws -> T
    ) throws -> T {
        try folderAccessCoordinator.perform(state: &state, operation)
    }

    func withFolderAccess<T>(
        state: inout ModManagerState,
        _ operation: () throws -> T
    ) -> T? {
        folderAccessCoordinator.performIfAvailable(state: &state, operation)
    }

    /// Notes what Seed Box did, without showing it.
    func record(_ message: String, in state: inout ModManagerState) {
        state.activityStatus = StatusEvent(severity: .info, message: message)
    }

    /// Notes that something the person asked for failed or was refused, and
    /// shows them why.
    func recordFailure(_ message: String, in state: inout ModManagerState) {
        state.activityStatus = StatusEvent(severity: .error, message: message)
        state.pendingActionNotice = ActionNotice(title: message)
    }

    /// Notes a problem Seed Box ran into on its own, such as while rescanning
    /// the Mods folder. It isn't shown, because every later scan can repeat it.
    func recordBackgroundProblem(_ message: String, in state: inout ModManagerState) {
        state.activityStatus = StatusEvent(severity: .error, message: message)
    }

    func setSelectedModSetID(_ id: String, in state: inout ModManagerState) {
        state.selectedModSetID = id
    }

    func standardizedPath(for url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
