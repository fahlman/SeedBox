import Foundation

/// The copy of a mod that an undo acts on. Its folder name isn't enough,
/// because another version can have taken its place since.
struct ModUndoTarget: Equatable, Sendable {
    let folderToken: String
    let uniqueID: String?
    let version: String?

    init(_ mod: ModInfo) {
        self.init(enabledFolderName: mod.enabledFolderName, manifest: mod.manifest)
    }

    init(_ archivedMod: ArchivedModInfo) {
        self.init(enabledFolderName: archivedMod.enabledFolderName, manifest: archivedMod.manifest)
    }

    private init(enabledFolderName: String, manifest: ModManifest?) {
        folderToken = enabledFolderName.normalizedFolderToken
        uniqueID = manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID
        version = manifest?.version?.trimmedNonEmpty
    }

    /// Whether one of these can't be restored beside the other: it would replace
    /// it, or stop because a different mod has the folder name.
    func isSameMod(as other: ModUndoTarget) -> Bool {
        folderToken == other.folderToken || (uniqueID != nil && uniqueID == other.uniqueID)
    }
}
