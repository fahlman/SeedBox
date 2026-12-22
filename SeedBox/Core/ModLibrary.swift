import Foundation

enum ModLibraryError: Error, Equatable, LocalizedError, Sendable {
    case modFolderMissing(URL)
    case destinationExists(URL)
    case hasEnabledAndDisabledCopies(String)
    case invalidDisabledName(String)
    case noInstallableMods(URL)
    case archivedModOutsideArchive(URL)

    var errorDescription: String? {
        switch self {
        case .modFolderMissing(let url):
            return AppStrings.Errors.modFolderDoesNotExist(at: url.path)
        case .destinationExists(let url):
            return AppStrings.Errors.modAlreadyExists(at: url.path)
        case .hasEnabledAndDisabledCopies(let folderName):
            return AppStrings.Errors.hasEnabledAndDisabledCopies(folderName: folderName)
        case .invalidDisabledName(let name):
            return AppStrings.Errors.disabledFolderNameCannotBeEnabled(name)
        case .noInstallableMods(let url):
            return AppStrings.Errors.noInstallableMods(at: url.path)
        case .archivedModOutsideArchive(let url):
            return AppStrings.Errors.archivedModOutsideArchive(at: url.path)
        }
    }
}

struct ModEnabledStateChange {
    var mod: ModInfo
    var destinationURL: URL
}

enum ModLibrary {
    static func scan(
        install: StardewInstall,
        fileManager: FileManager = .default
    ) throws -> [ModInfo] {
        try scanWithDiagnostics(install: install, fileManager: fileManager).mods
    }

    static func scanWithDiagnostics(
        install: StardewInstall,
        fileManager: FileManager = .default
    ) throws -> ModLibraryScanResult {
        guard fileManager.directoryExists(at: install.modDirectoryURL) else {
            throw ModLibraryError.modFolderMissing(install.modDirectoryURL)
        }
        let interruptedMove = try undoInterruptedMove(
            in: install,
            fileManager: fileManager
        )
        // Staged mods are gone by now unless an interrupted install still has to
        // be undone, or they couldn't be deleted. They don't count as mods.
        let keepsStagedMods = interruptedMove?.willRetry == true

        var invalidFolders: [InvalidModFolder] = []
        var folders: [URL] = []
        for url in try fileManager.contentsOfDirectory(
            at: install.modDirectoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) {
            guard url.lastPathComponent != ".DS_Store" else {
                continue
            }
            guard !ModInstallWorkflow.isStagingDirectory(url) else {
                if !keepsStagedMods {
                    invalidFolders.append(
                        InvalidModFolder(
                            url: url,
                            folderName: url.lastPathComponent,
                            reason: AppStrings.Problems.leftoverFolder
                        )
                    )
                }
                continue
            }

            let isSymbolicLink = (try? url.resourceValues(
                forKeys: [.isSymbolicLinkKey]
            ).isSymbolicLink) ?? false
            guard !isSymbolicLink else {
                // Deleting or renaming a linked folder would silently operate on
                // whatever it points at, so linked folders are surfaced instead
                // of managed.
                if fileManager.directoryExists(at: url) {
                    invalidFolders.append(
                        InvalidModFolder(
                            url: url,
                            folderName: url.lastPathComponent,
                            reason: AppStrings.Problems.linkedFolder
                        )
                    )
                }
                continue
            }

            if fileManager.directoryExists(at: url) {
                folders.append(url)
            }
        }
        let scannedMods = folders.compactMap { url -> ModInfo? in
            let manifestURL = ModManifestReader.findManifest(in: url, fileManager: fileManager)
            guard let manifestURL else {
                invalidFolders.append(
                    InvalidModFolder(
                        url: url,
                        folderName: url.lastPathComponent,
                        reason: AppStrings.Problems.missingManifest
                    )
                )
                return nil
            }

            return ModInfo(
                folderName: url.lastPathComponent,
                url: url,
                isEnabled: !url.lastPathComponent.hasPrefix("."),
                manifest: ModManifestReader.loadManifest(at: manifestURL)
            )
        }

        let sortedMods = disambiguatedIDs(for: scannedMods)
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }

        let sortedInvalidFolders = invalidFolders.sorted { lhs, rhs in
            lhs.folderName.localizedCaseInsensitiveCompare(rhs.folderName) == .orderedAscending
        }

        return ModLibraryScanResult(
            mods: ModDependencyGraph(mods: sortedMods).resolvedMods(),
            invalidFolders: sortedInvalidFolders,
            interruptedMove: interruptedMove
        )
    }

    /// Undoes an interrupted move before a scan. A move that can't be undone is
    /// returned instead of thrown, so the mods that are there still show.
    private static func undoInterruptedMove(
        in install: StardewInstall,
        fileManager: FileManager
    ) throws -> InterruptedMoveIssue? {
        let context = install.fileMoveTransactionContext()
        var issue: InterruptedMoveIssue?
        do {
            try FileMoveTransaction.recoverIfNeeded(
                context: context,
                fileManager: fileManager
            )
        } catch {
            issue = InterruptedMoveIssue(
                detail: error.localizedDescription,
                willRetry: FileMoveTransaction.isUndoPending(context: context)
            )
        }

        // The move may still need a mod that an interrupted install staged.
        if issue?.willRetry != true {
            try ModInstallWorkflow.removeAbandonedStagingDirectories(
                in: install.modDirectoryURL,
                fileManager: fileManager
            )
        }
        return issue
    }

    static func setEnabled(
        _ mod: ModInfo,
        enabled: Bool,
        install: StardewInstall,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard mod.isEnabled != enabled else {
            return mod.url
        }

        guard let change = try applyEnabledStates(
            to: [mod],
            install: install,
            fileManager: fileManager,
            shouldEnable: { _ in enabled }
        ).first else {
            return mod.url
        }
        return change.destinationURL
    }

    /// Throws when a mod is on and a copy that is off has the same folder name,
    /// because turning it off would need that name.
    static func checkEveryModCanBeTurnedOff(_ mods: [ModInfo]) throws {
        let placesOfCopiesOff = Set(mods.filter { !$0.isEnabled }.map(place(of:)))
        if let mod = mods.first(where: { $0.isEnabled && placesOfCopiesOff.contains(place(of: $0)) }) {
            throw ModLibraryError.hasEnabledAndDisabledCopies(mod.enabledFolderName)
        }
    }

    /// Where a mod is, whether it is on or off.
    private static func place(of mod: ModInfo) -> [String] {
        [mod.url.deletingLastPathComponent().path, mod.enabledFolderName.normalizedFolderToken]
    }

    static func applyEnabledStates(
        to mods: [ModInfo],
        install: StardewInstall,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil,
        shouldEnable: (ModInfo) -> Bool
    ) throws -> [ModEnabledStateChange] {
        // Two copies of a mod can share a folder name, one on and one off. When
        // the mod should be on, it already is, and the other copy stays off.
        let placesInUse = Set(mods.filter(\.isEnabled).map(place(of:)))
        var changes: [ModEnabledStateChange] = []
        var operations: [FileMoveOperation] = []

        for mod in mods {
            let enabled = shouldEnable(mod)
            guard mod.isEnabled != enabled,
                  !enabled || !placesInUse.contains(place(of: mod))
            else {
                continue
            }

            let destinationURL = try enabledDestinationURL(
                for: mod,
                enabled: enabled,
                fileManager: fileManager
            )
            changes.append(
                ModEnabledStateChange(
                    mod: mod,
                    destinationURL: destinationURL
                )
            )
            operations.append(
                FileMoveOperation(
                    sourceURL: mod.url,
                    destinationURL: destinationURL
                )
            )
        }

        try FileMoveTransaction.perform(
            operations,
            context: install.fileMoveTransactionContext(),
            fileManager: fileManager,
            moveItem: moveItem
        )
        return changes
    }

    private static func enabledDestinationURL(
        for mod: ModInfo,
        enabled: Bool,
        fileManager: FileManager
    ) throws -> URL {
        let destinationName: String
        if enabled {
            destinationName = mod.folderName.trimmingPrefix(Character("."))
            guard !destinationName.isEmpty else {
                throw ModLibraryError.invalidDisabledName(mod.folderName)
            }
        } else {
            destinationName = "." + mod.folderName.trimmingPrefix(Character("."))
        }

        let destinationURL = mod.url
            .deletingLastPathComponent()
            .appendingPathComponent(destinationName)

        if fileManager.fileExists(atPath: destinationURL.path) {
            throw ModLibraryError.hasEnabledAndDisabledCopies(mod.enabledFolderName)
        }

        return destinationURL
    }

    static func previewImport(
        from sourceURLs: [URL],
        into install: StardewInstall,
        fileManager: FileManager = .default
    ) throws -> ModImportPreview {
        try ModInstallWorkflow.previewImport(
            from: sourceURLs,
            into: install,
            fileManager: fileManager
        )
    }

    static func installPreview(
        _ preview: ModImportPreview,
        into install: StardewInstall,
        enabled: Bool = true,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws -> ModInstallResult {
        try ModInstallWorkflow.installPreview(
            preview,
            into: install,
            enabled: enabled,
            archiveDirectory: archiveDirectory,
            fileManager: fileManager,
            moveItem: moveItem
        )
    }

    static func discardImportPreview(
        _ preview: ModImportPreview,
        fileManager: FileManager = .default
    ) {
        ModInstallWorkflow.discardImportPreview(preview, fileManager: fileManager)
    }

    static func archive(
        _ mod: ModInfo,
        into install: StardewInstall,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> URL {
        try ModArchive.archive(
            mod.url,
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .deleted,
            fileManager: fileManager
        )
    }

    /// Archives copies of a mod that is installed twice. A copy that shares its
    /// folder with other mods leaves them there.
    static func archiveCopies(
        _ mods: [ModInfo],
        into install: StardewInstall,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> [URL] {
        try ModArchive.archive(
            mods.map { mod in
                ModManifestReader.holdsOnlyOneMod(mod.url, fileManager: fileManager)
                    ? mod.url
                    : ownFolderURL(of: mod, fileManager: fileManager)
            },
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .deleted,
            fileManager: fileManager
        )
    }

    /// Gives a copy of a mod the player's files from another copy that it doesn't
    /// have. Someone may have set it up already, so nothing in it is replaced.
    /// Returns false if something couldn't be copied.
    static func carryPlayerFiles(
        from oldCopy: ModInfo,
        to newCopy: ModInfo,
        fileManager: FileManager = .default
    ) -> Bool {
        !ModPlayerFiles.carry(
            from: ownFolderURL(of: oldCopy, fileManager: fileManager),
            to: ownFolderURL(of: newCopy, fileManager: fileManager),
            replacingSettings: false,
            fileManager: fileManager
        ).failed
    }

    /// The folder that holds the mod's manifest. It can be inside the one in Mods.
    private static func ownFolderURL(of mod: ModInfo, fileManager: FileManager) -> URL {
        ModManifestReader.findManifest(in: mod.url, fileManager: fileManager)?
            .deletingLastPathComponent() ?? mod.url
    }

    static func restoreArchivedMods(
        _ archivedMods: [ArchivedModInfo],
        into install: StardewInstall,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws -> [RestoredModResult] {
        guard fileManager.directoryExists(at: install.modDirectoryURL) else {
            throw ModLibraryError.modFolderMissing(install.modDirectoryURL)
        }

        let resolvedArchiveDirectory = archiveDirectory ?? install.archivedModsDirectoryURL
        let transactionContext = install.fileMoveTransactionContext(
            archiveDirectory: resolvedArchiveDirectory
        )
        try FileMoveTransaction.recoverIfNeeded(
            context: transactionContext,
            fileManager: fileManager,
            moveItem: moveItem
        )
        let currentLocations = ModInstalledCatalog.locations(
            in: install.modDirectoryURL,
            fileManager: fileManager
        )
        let topFolderURLsByToken = ModInstalledCatalog.topFolderURLsByToken(for: currentLocations)
        var claimedCurrentPaths: Set<String> = []
        var restorePlans: [(
            archivedMod: ArchivedModInfo,
            destinationURL: URL,
            currentURL: URL?
        )] = []

        for archivedMod in archivedMods {
            try validateArchivedModIsInsideArchive(
                archivedMod,
                archiveDirectory: resolvedArchiveDirectory
                    .standardizedFileURL
                    .resolvingSymlinksInPath()
            )
            guard fileManager.directoryExists(at: archivedMod.url) else {
                throw ModLibraryError.modFolderMissing(archivedMod.url)
            }

            let folderToken = archivedMod.enabledFolderName.normalizedFolderToken
            let matchingLocation = ModInstalledCatalog.matchingInstalledMod(
                normalizedUniqueID: archivedMod.manifest?.normalizedUniqueID,
                destinationToken: folderToken,
                installedMods: currentLocations
            )
            // A folder around mods was archived whole. If it holds one mod, it takes the
            // place of that mod, never of others beside it. If it holds several, it takes
            // the place of the folder with its name, never of a mod elsewhere.
            let currentURL: URL?
            if ModManifestReader.directoryContainsManifest(archivedMod.url) {
                currentURL = matchingLocation?.url
            } else if ModManifestReader.holdsOnlyOneMod(archivedMod.url, fileManager: fileManager) {
                currentURL = matchingLocation.map { location in
                    ModManifestReader.holdsOnlyOneMod(location.topFolderURL, fileManager: fileManager)
                        ? location.topFolderURL
                        : location.url
                }
            } else {
                currentURL = topFolderURLsByToken[folderToken]
            }
            let destinationURL = currentURL
                ?? install.modDirectoryURL.appendingPathComponent(archivedMod.folderName)

            if currentURL == nil {
                if let otherFolderURL = topFolderURLsByToken[folderToken] {
                    throw ModLibraryError.destinationExists(otherFolderURL)
                }
                if fileManager.fileExists(atPath: destinationURL.path) {
                    throw ModLibraryError.destinationExists(destinationURL)
                }
            }
            if let currentURL,
               !claimedCurrentPaths.insert(currentURL.standardizedFileURL.path).inserted {
                throw ModLibraryError.destinationExists(currentURL)
            }

            restorePlans.append(
                (
                    archivedMod: archivedMod,
                    destinationURL: destinationURL,
                    currentURL: currentURL
                )
            )
        }

        let archivedCurrentURLs = try ModArchive.archive(
            restorePlans.compactMap(\.currentURL),
            thenPerforming: restorePlans.map {
                FileMoveOperation(
                    sourceURL: $0.archivedMod.url,
                    destinationURL: $0.destinationURL
                )
            },
            in: resolvedArchiveDirectory,
            reason: .updated,
            context: transactionContext,
            fileManager: fileManager,
            moveItem: moveItem
        )

        for plan in restorePlans {
            ModArchive.removeContainerIfEmpty(
                plan.archivedMod.containerURL,
                fileManager: fileManager
            )
        }

        let results = restorePlans.map { plan in
            RestoredModResult(
                sourceURL: plan.archivedMod.url,
                destinationURL: plan.destinationURL,
                archivedCurrentURL: plan.currentURL.flatMap { archivedCurrentURLs[$0] },
                displayName: plan.archivedMod.displayName,
                version: plan.archivedMod.manifest?.version?.trimmedNonEmpty
            )
        }
        return results
    }

    @discardableResult
    static func deleteArchivedMods(
        _ archivedMods: [ArchivedModInfo],
        in install: StardewInstall,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> Int {
        let archiveDirectory = archiveDirectory ?? install.archivedModsDirectoryURL
        let moveContext = install.fileMoveTransactionContext(archiveDirectory: archiveDirectory)
        try FileMoveTransaction.requireNoPendingUndo(context: moveContext)
        // Another Mods folder may have no other copy of the mod. Restoring one that
        // it needs is fine, because then the mod isn't lost.
        let neededPaths = FileMoveTransaction.pathsNeededByOtherFolders(
            than: moveContext,
            fileManager: fileManager
        )
        if let neededMod = archivedMods.first(where: { FileMoveTransaction.isNeeded($0.url, by: neededPaths) }) {
            throw InterruptedMoveError.neededByOtherFolder(modName: neededMod.displayName)
        }

        var deletedCount = 0
        let resolvedArchiveDirectory = archiveDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()

        for archivedMod in archivedMods {
            try validateArchivedModIsInsideArchive(
                archivedMod,
                archiveDirectory: resolvedArchiveDirectory
            )

            guard fileManager.directoryExists(at: archivedMod.url) else {
                throw ModLibraryError.modFolderMissing(archivedMod.url)
            }

            // Deleting it was asked for, so a lock doesn't stop it halfway.
            try fileManager.unlockItem(at: archivedMod.url)
            try fileManager.removeItem(at: archivedMod.url)
            deletedCount += 1
            ModArchive.removeContainerIfEmpty(
                archivedMod.containerURL,
                fileManager: fileManager
            )
        }

        return deletedCount
    }

    private static func validateArchivedModIsInsideArchive(
        _ archivedMod: ArchivedModInfo,
        archiveDirectory: URL
    ) throws {
        let containerURL = archivedMod.containerURL
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let archivedModURL = archivedMod.url
            .standardizedFileURL
            .resolvingSymlinksInPath()

        guard containerURL.deletingLastPathComponent() == archiveDirectory,
              archivedModURL.deletingLastPathComponent() == containerURL
        else {
            throw ModLibraryError.archivedModOutsideArchive(archivedMod.url)
        }
    }

    private static func disambiguatedIDs(for mods: [ModInfo]) -> [ModInfo] {
        let duplicateIDs = Dictionary(grouping: mods, by: \.id)
            .filter { $0.value.count > 1 }
            .keys

        guard !duplicateIDs.isEmpty else {
            return mods
        }

        return mods.map { mod in
            guard duplicateIDs.contains(mod.id) else {
                return mod
            }

            var disambiguatedMod = mod
            disambiguatedMod.id = "\(mod.id)#\(mod.folderName)"
            return disambiguatedMod
        }
    }
}
