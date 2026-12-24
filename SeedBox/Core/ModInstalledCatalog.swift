import Foundation

/// An installed mod, at the folder that holds its manifest. Replacing or
/// archiving that folder affects no other mod.
struct InstalledModLocation: Equatable {
    var url: URL
    /// The folder directly inside Mods that `url` is in. It is the mod's own
    /// folder unless the mod is grouped inside another one.
    var topFolderURL: URL
    var manifest: ModManifest?

    var folderName: String {
        url.lastPathComponent
    }

    /// A mod inside another folder is off when that folder is.
    var isEnabled: Bool {
        !topFolderURL.lastPathComponent.hasPrefix(".")
    }

    var displayName: String {
        manifest?.name ?? folderName.trimmingPrefix(Character("."))
    }

    var version: String? {
        manifest?.version?.trimmedNonEmpty
    }

    var normalizedUniqueID: String? {
        manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID
    }

    fileprivate var isDirectlyInsideMods: Bool {
        url.standardizedFileURL.path == topFolderURL.standardizedFileURL.path
    }
}

enum ModInstalledCatalog {
    static func locations(
        in modsDirectory: URL,
        fileManager: FileManager
    ) -> [InstalledModLocation] {
        let topFolderURLs = (try? fileManager.contentsOfDirectory(
            at: modsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )) ?? []

        return topFolderURLs
            .filter {
                fileManager.directoryExists(at: $0) && !ModInstallWorkflow.isStagingDirectory($0)
            }
            .flatMap { topFolderURL -> [InstalledModLocation] in
                let manifestURLs = ModManifestReader.findManifests(
                    in: topFolderURL,
                    fileManager: fileManager
                )
                guard !manifestURLs.isEmpty else {
                    return [
                        InstalledModLocation(
                            url: topFolderURL,
                            topFolderURL: topFolderURL,
                            manifest: nil
                        )
                    ]
                }

                return manifestURLs.map { manifestURL in
                    InstalledModLocation(
                        url: manifestURL.deletingLastPathComponent(),
                        topFolderURL: topFolderURL,
                        manifest: ModManifestReader.loadManifest(at: manifestURL)
                    )
                }
            }
    }

    static func topFolderURLsByToken(for locations: [InstalledModLocation]) -> [String: URL] {
        var urlsByToken: [String: URL] = [:]
        for location in locations {
            let token = location.topFolderURL.lastPathComponent.normalizedFolderToken
            guard !token.isEmpty, urlsByToken[token] == nil else {
                continue
            }

            urlsByToken[token] = location.topFolderURL
        }

        return urlsByToken
    }

    /// Matches by manifest unique ID when one is available, falling back to
    /// the normalized destination folder name when either mod has no ID. Two
    /// mods with different IDs are never the same mod, whatever their folders
    /// are called. The name of a folder that groups other mods never matches,
    /// because replacing it would remove them. If the mod has several copies,
    /// this is the one in use.
    static func matchingInstalledMod(
        normalizedUniqueID: String?,
        destinationToken: String,
        installedMods: [InstalledModLocation]
    ) -> InstalledModLocation? {
        if let normalizedUniqueID,
           let match = installedMods.filter({ installedMod in
               installedMod.normalizedUniqueID == normalizedUniqueID
           }).copyInUse() {
            return match
        }

        return installedMods.filter { installedMod in
            installedMod.isDirectlyInsideMods
                && installedMod.folderName.normalizedFolderToken == destinationToken
                && (normalizedUniqueID == nil || installedMod.normalizedUniqueID == nil)
        }.copyInUse()
    }
}
