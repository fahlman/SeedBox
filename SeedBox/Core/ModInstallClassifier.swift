import Foundation

/// How a single install candidate relates to the Mods folder and to the other
/// candidates in the same selection.
struct ClassifiedInstallCandidate {
    enum Resolution {
        /// Nothing stands in the way; install to this destination.
        case install(destinationURL: URL)
        /// A different copy of this mod is installed; replacement policy
        /// decides whether it is replaced or skipped.
        case existingDiffers(InstalledModLocation)
        /// The candidate is the installed copy itself.
        case alreadyInstalledSameSource(InstalledModLocation)
        /// An earlier candidate in the same selection claims this mod.
        case duplicateInSelection(pendingURL: URL?)
    }

    var candidate: ModInstallCandidate
    var destinationFolderName: String
    var resolution: Resolution
}

/// The single decision tree shared by `installMods` and `previewImport`, so a
/// preview always describes exactly what an install would do.
struct ModInstallClassifier {
    private let modDirectoryURL: URL
    private let enabled: Bool
    private let installedMods: [InstalledModLocation]
    private let topFolderURLsByToken: [String: URL]
    private let fileManager: FileManager
    private var pendingIdentities: Set<ModInstallIdentity> = []
    private var pendingReplacementPaths: Set<String> = []
    private var pendingInstalls: [InstalledModLocation] = []

    init(install: StardewInstall, enabled: Bool, fileManager: FileManager) {
        modDirectoryURL = install.modDirectoryURL
        self.enabled = enabled
        self.fileManager = fileManager
        installedMods = ModInstalledCatalog.locations(
            in: install.modDirectoryURL,
            fileManager: fileManager
        )
        topFolderURLsByToken = ModInstalledCatalog.topFolderURLsByToken(for: installedMods)
    }

    mutating func classify(_ candidate: ModInstallCandidate) throws -> ClassifiedInstallCandidate {
        let destinationFolderName = ModInstallPlanner.destinationFolderName(
            for: candidate.destinationFolderName,
            enabled: enabled
        )
        let folderName = destinationFolderName.trimmingPrefix(Character("."))
        guard !folderName.isEmpty else {
            throw ModLibraryError.invalidDisabledName(candidate.destinationFolderName)
        }

        let destinationToken = folderName.normalizedFolderToken
        let resolution = try resolve(
            candidate,
            operationIdentity: ModInstallPlanner.identity(for: candidate) ?? .folderToken(destinationToken),
            destinationToken: destinationToken,
            destinationURL: modDirectoryURL.appendingPathComponent(destinationFolderName)
        )

        let resolvedFolderName = if case .install(let installURL) = resolution {
            installURL.lastPathComponent
        } else {
            destinationFolderName
        }

        return ClassifiedInstallCandidate(
            candidate: candidate,
            destinationFolderName: resolvedFolderName,
            resolution: resolution
        )
    }

    private mutating func resolve(
        _ candidate: ModInstallCandidate,
        operationIdentity: ModInstallIdentity,
        destinationToken: String,
        destinationURL: URL
    ) throws -> ClassifiedInstallCandidate.Resolution {
        let normalizedUniqueID = candidate.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID
        let pendingInstall = ModInstalledCatalog.matchingInstalledMod(
            normalizedUniqueID: normalizedUniqueID,
            destinationToken: destinationToken,
            installedMods: pendingInstalls
        )
        if pendingInstall != nil || pendingIdentities.contains(operationIdentity) {
            return .duplicateInSelection(pendingURL: pendingInstall?.url)
        }

        if let existingMod = ModInstalledCatalog.matchingInstalledMod(
            normalizedUniqueID: normalizedUniqueID,
            destinationToken: destinationToken,
            installedMods: installedMods
        ) {
            // One import can match by ID and another by folder name. Only one of
            // them can take the installed mod's place.
            guard pendingReplacementPaths.insert(existingMod.url.standardizedFileURL.path).inserted else {
                return .duplicateInSelection(pendingURL: existingMod.url)
            }
            pendingIdentities.insert(operationIdentity)
            if ModInstallPlanner.sameFileURL(candidate.sourceURL, existingMod.url) {
                return .alreadyInstalledSameSource(existingMod)
            }
            return .existingDiffers(existingMod)
        }

        // Another folder already has this name, so this mod goes beside it.
        let installURL = isTaken(destinationToken) ? availableURL(beside: destinationURL) : destinationURL
        if fileManager.fileExists(atPath: installURL.path),
           !fileManager.directoryExists(at: installURL) {
            throw ModLibraryError.destinationExists(installURL)
        }

        pendingIdentities.insert(operationIdentity)
        pendingInstalls.append(
            InstalledModLocation(
                url: installURL,
                topFolderURL: installURL,
                manifest: candidate.manifest
            )
        )
        return .install(destinationURL: installURL)
    }

    /// Whether an installed mod, or one that this import adds, has the folder name.
    private func isTaken(_ folderToken: String) -> Bool {
        topFolderURLsByToken[folderToken] != nil
            || pendingInstalls.contains { $0.folderName.normalizedFolderToken == folderToken }
    }

    /// Adds the first number that gives a name no other folder or pending
    /// install has.
    private func availableURL(beside url: URL) -> URL {
        var suffix = 2
        while true {
            let candidateURL = modDirectoryURL
                .appendingPathComponent("\(url.lastPathComponent) \(suffix)")
            if !isTaken(candidateURL.lastPathComponent.normalizedFolderToken),
               !fileManager.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }
            suffix += 1
        }
    }
}
