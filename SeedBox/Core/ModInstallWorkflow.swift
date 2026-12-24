import Foundation

enum ModInstallWorkflow {
    static let installStagingDirectoryPrefix = ".seedbox-install-staging-"
    private static let installStagingMarkerFileName = ".seedbox-staging"
    private static let maximumPreservedConfigByteCount = 64 * 1_024 * 1_024

    static func installMods(
        from sourceURLs: [URL],
        into install: StardewInstall,
        enabled: Bool = true,
        replacementPolicy: ModInstallReplacementPolicy = .newerOnly,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws -> ModInstallResult {
        guard fileManager.directoryExists(at: install.modDirectoryURL) else {
            throw ModLibraryError.modFolderMissing(install.modDirectoryURL)
        }

        let resolvedArchiveDirectory = archiveDirectory ?? install.archivedModsDirectoryURL
        let transactionContext = install.fileMoveTransactionContext(
            archiveDirectory: resolvedArchiveDirectory
        )
        try FileMoveTransaction.recoverIfNeeded(
            context: transactionContext,
            fileManager: fileManager
        )
        try removeAbandonedStagingDirectories(
            in: install.modDirectoryURL,
            fileManager: fileManager
        )

        let installSources = try ModInstallSourceResolver.resolveAll(
            from: sourceURLs,
            temporaryDirectory: install.temporaryDirectory,
            fileManager: fileManager
        )
        let temporaryExtractionDirectories = installSources
            .compactMap(\.temporaryExtractionDirectory)
        defer {
            for temporaryExtractionDirectory in temporaryExtractionDirectories {
                try? fileManager.removeItem(at: temporaryExtractionDirectory)
            }
        }

        var result = ModInstallResult()
        var pendingOperations: [PendingInstallOperation] = []
        var classifier = ModInstallClassifier(
            install: install,
            enabled: enabled,
            fileManager: fileManager
        )

        for (sourceURL, installSource) in zip(sourceURLs, installSources) {
            guard !installSource.candidates.isEmpty else {
                throw ModLibraryError.noInstallableMods(sourceURL)
            }

            let skippedCount = result.skipped.count
            for candidate in installSource.candidates {
                switch try classifier.classify(candidate).resolution {
                case .duplicateInSelection(let pendingURL):
                    result.skipped.append(
                        ModInstallPlanner.skippedResult(
                            for: candidate,
                            existingURL: pendingURL,
                            reason: .duplicateInSelection
                        )
                    )
                case .alreadyInstalledSameSource(let existingMod):
                    result.skipped.append(
                        ModInstallPlanner.skippedResult(
                            for: candidate,
                            existingMod: existingMod,
                            reason: .alreadyInstalled
                        )
                    )
                case .existingDiffers(let existingMod):
                    if ModInstallPlanner.shouldReplace(
                        candidate: candidate,
                        existingMod: existingMod,
                        policy: replacementPolicy
                    ) {
                        pendingOperations.append(
                            .update(
                                candidate: candidate,
                                existingMod: existingMod,
                                replacementKind: ModInstallPlanner.replacementKind(
                                    candidate: candidate,
                                    existingMod: existingMod
                                )
                            )
                        )
                    } else {
                        result.skipped.append(
                            ModInstallPlanner.skippedResult(
                                for: candidate,
                                existingMod: existingMod,
                                reason: .alreadyInstalled
                            )
                        )
                    }
                case .install(let destinationURL):
                    pendingOperations.append(.install(candidate: candidate, destinationURL: destinationURL))
                }
            }
            if result.skipped.count == skippedCount {
                result.completedSourceURLs.append(sourceURL)
            }
        }

        guard !pendingOperations.isEmpty else {
            return result
        }

        var requiredStagingByteCount: UInt64 = 0
        for pendingOperation in pendingOperations {
            let candidate: ModInstallCandidate
            switch pendingOperation {
            case .install(let pendingCandidate, _),
                 .update(let pendingCandidate, _, _):
                candidate = pendingCandidate
            }
            let usage = try ModImportSecurity.validateImportTree(
                at: candidate.sourceURL,
                fileManager: fileManager
            )
            let (newTotal, didOverflow) = requiredStagingByteCount.addingReportingOverflow(
                usage.totalByteCount
            )
            requiredStagingByteCount = didOverflow ? .max : newTotal
        }
        try ModImportSecurity.validateAvailableCapacity(
            for: requiredStagingByteCount,
            sourceURL: sourceURLs.first ?? install.modDirectoryURL,
            destinationDirectoryURL: install.modDirectoryURL
        )

        let stagingDirectoryURL = install.modDirectoryURL.appendingPathComponent(
            "\(installStagingDirectoryPrefix)\(UUID().uuidString)",
            isDirectory: true
        )
        try createStagingDirectory(at: stagingDirectoryURL, fileManager: fileManager)
        defer {
            // If the moves failed and couldn't all be undone, the next scan
            // still needs the staged mods and somewhere to put them back.
            if !FileMoveTransaction.isUndoPending(context: transactionContext) {
                try? removeStagingDirectory(at: stagingDirectoryURL, fileManager: fileManager)
            }
        }

        var stagedOperations: [StagedInstallOperation] = []
        for (index, pendingOperation) in pendingOperations.enumerated() {
            let candidate: ModInstallCandidate
            let destinationURL: URL
            let existingMod: InstalledModLocation?
            let replacementKind: ModReplacementKind?
            switch pendingOperation {
            case .install(let pendingCandidate, let pendingDestinationURL):
                candidate = pendingCandidate
                destinationURL = pendingDestinationURL
                existingMod = nil
                replacementKind = nil
            case .update(
                let pendingCandidate,
                let pendingExistingMod,
                let pendingReplacementKind
            ):
                candidate = pendingCandidate
                destinationURL = pendingExistingMod.url
                existingMod = pendingExistingMod
                replacementKind = pendingReplacementKind
            }

            let stagedURL = stagingDirectoryURL.appendingPathComponent(
                "\(index)-\(candidate.sourceURL.lastPathComponent)",
                isDirectory: true
            )
            try fileManager.copyItem(at: candidate.sourceURL, to: stagedURL)
            // A copy is locked like its original, and then it can't be moved into place.
            try fileManager.unlockItem(at: stagedURL)
            _ = try ModImportSecurity.validateImportTree(
                at: stagedURL,
                fileManager: fileManager
            )
            let configOutcome = existingMod.map {
                preserveUserConfig(
                    from: $0.url,
                    to: stagedURL,
                    fileManager: fileManager
                )
            } ?? .nothingToPreserve
            stagedOperations.append(
                StagedInstallOperation(
                    candidate: candidate,
                    stagedURL: stagedURL,
                    destinationURL: destinationURL,
                    existingMod: existingMod,
                    replacementKind: replacementKind,
                    configOutcome: configOutcome,
                    archivedURL: nil
                )
            )
        }

        let existingURLs = stagedOperations.compactMap { $0.existingMod?.url }
        let archivePlan = try existingURLs.isEmpty
            ? nil
            : ModArchive.prepareArchiveMoves(
                for: existingURLs,
                in: resolvedArchiveDirectory,
                reason: .updated,
                fileManager: fileManager
            )
        let archiveURLsBySourcePath = Dictionary(
            uniqueKeysWithValues: (archivePlan?.operations ?? []).map {
                ($0.sourceURL.standardizedFileURL.path, $0.destinationURL)
            }
        )
        for index in stagedOperations.indices {
            guard let existingURL = stagedOperations[index].existingMod?.url else {
                continue
            }
            guard let archivedURL = archiveURLsBySourcePath[existingURL.standardizedFileURL.path] else {
                throw CocoaError(.fileWriteUnknown)
            }
            stagedOperations[index].archivedURL = archivedURL
        }

        let installMoves = stagedOperations.map {
            FileMoveOperation(
                sourceURL: $0.stagedURL,
                destinationURL: $0.destinationURL
            )
        }
        do {
            try FileMoveTransaction.perform(
                (archivePlan?.operations ?? []) + installMoves,
                context: transactionContext,
                fileManager: fileManager,
                moveItem: moveItem
            )
        } catch {
            if let archivePlan {
                ModArchive.removeContainerIfEmpty(
                    archivePlan.containerURL,
                    fileManager: fileManager
                )
            }
            throw error
        }

        for operation in stagedOperations {
            if let existingMod = operation.existingMod,
               let replacementKind = operation.replacementKind,
               let archivedURL = operation.archivedURL {
                result.updated.append(
                    UpdatedModResult(
                        sourceURL: operation.candidate.sourceURL,
                        destinationURL: operation.destinationURL,
                        archivedURL: archivedURL,
                        displayName: ModInstallPlanner.displayName(
                            for: operation.candidate,
                            fallback: existingMod.displayName
                        ),
                        previousVersion: existingMod.version,
                        installedVersion: operation.candidate.manifest?.version?.trimmedNonEmpty,
                        replacementKind: replacementKind,
                        preservedConfig: operation.configOutcome == .preserved,
                        configPreservationFailed: operation.configOutcome == .failed
                    )
                )
            } else {
                result.installed.append(
                    InstalledModResult(
                        sourceURL: operation.candidate.sourceURL,
                        destinationURL: operation.destinationURL,
                        displayName: ModInstallPlanner.displayName(for: operation.candidate),
                        version: operation.candidate.manifest?.version?.trimmedNonEmpty
                    )
                )
            }
        }

        return result
    }

    static func previewImport(
        from sourceURLs: [URL],
        into install: StardewInstall,
        fileManager: FileManager = .default
    ) throws -> ModImportPreview {
        guard fileManager.directoryExists(at: install.modDirectoryURL) else {
            throw ModLibraryError.modFolderMissing(install.modDirectoryURL)
        }

        let installSources = try ModInstallSourceResolver.resolveAll(
            from: sourceURLs,
            temporaryDirectory: install.temporaryDirectory,
            fileManager: fileManager
        )
        var items: [ModImportPreviewItem] = []
        let temporaryExtractionDirectories = installSources
            .compactMap(\.temporaryExtractionDirectory)
        // On success the extraction directories outlive this call: the preview
        // owns them until it is installed or discarded.
        var shouldRemoveTemporaryExtractionDirectories = true
        defer {
            if shouldRemoveTemporaryExtractionDirectories {
                for temporaryExtractionDirectory in temporaryExtractionDirectories {
                    try? fileManager.removeItem(at: temporaryExtractionDirectory)
                }
            }
        }

        var classifier = ModInstallClassifier(
            install: install,
            enabled: true,
            fileManager: fileManager
        )

        for (sourceURL, installSource) in zip(sourceURLs, installSources) {
            guard !installSource.candidates.isEmpty else {
                throw ModLibraryError.noInstallableMods(sourceURL)
            }

            for candidate in installSource.candidates {
                let classified = try classifier.classify(candidate)
                let action: ModImportPreviewAction
                let existingMod: InstalledModLocation?

                switch classified.resolution {
                case .duplicateInSelection:
                    existingMod = nil
                    action = .duplicateInSelection
                case .alreadyInstalledSameSource(let match):
                    existingMod = match
                    action = .alreadyInstalled
                case .existingDiffers(let match):
                    existingMod = match
                    action = ModInstallPlanner.previewAction(candidate: candidate, existingMod: match)
                case .install:
                    existingMod = nil
                    action = .install
                }

                items.append(
                    ModImportPreviewItem(
                        selectedURL: sourceURL,
                        sourceURL: candidate.sourceURL,
                        displayName: ModInstallPlanner.displayName(for: candidate, fallback: existingMod?.displayName),
                        selectedVersion: candidate.manifest?.version?.trimmedNonEmpty,
                        existingVersion: existingMod?.version,
                        destinationFolderName: classified.destinationFolderName,
                        existingFolderName: existingMod?.folderName,
                        action: action,
                        typeText: ModInstallPlanner.typeText(for: candidate.manifest)
                    )
                )
            }
        }

        shouldRemoveTemporaryExtractionDirectories = false
        return ModImportPreview(
            sourceURLs: sourceURLs,
            items: items,
            temporaryExtractionDirectories: temporaryExtractionDirectories
        )
    }

    static func installPreview(
        _ preview: ModImportPreview,
        into install: StardewInstall,
        enabled: Bool = true,
        archiveDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> ModInstallResult {
        var result = try installMods(
            from: preview.installableItems.map(\.sourceURL),
            into: install,
            enabled: enabled,
            replacementPolicy: .replaceExisting,
            archiveDirectory: archiveDirectory,
            fileManager: fileManager
        )
        // These are the mods' own folders. Report the files the person chose.
        let completedModURLs = Set(result.completedSourceURLs)
        result.completedSourceURLs = preview.sourceURLs.filter { selectedURL in
            preview.items.allSatisfy { item in
                item.selectedURL != selectedURL || completedModURLs.contains(item.sourceURL)
            }
        }
        return result
    }

    static func discardImportPreview(
        _ preview: ModImportPreview,
        fileManager: FileManager = .default
    ) {
        for temporaryExtractionDirectory in preview.temporaryExtractionDirectories {
            try? fileManager.removeItem(at: temporaryExtractionDirectory)
        }
    }

    private enum PendingInstallOperation {
        case install(candidate: ModInstallCandidate, destinationURL: URL)
        case update(candidate: ModInstallCandidate, existingMod: InstalledModLocation, replacementKind: ModReplacementKind)
    }

    private enum ConfigPreservationOutcome: Equatable {
        case nothingToPreserve
        case preserved
        case failed
    }

    private struct StagedInstallOperation {
        var candidate: ModInstallCandidate
        var stagedURL: URL
        var destinationURL: URL
        var existingMod: InstalledModLocation?
        var replacementKind: ModReplacementKind?
        var configOutcome: ConfigPreservationOutcome
        var archivedURL: URL?
    }

    /// Makes a staging folder with the marker that lets
    /// `removeAbandonedStagingDirectories` delete it.
    static func createStagingDirectory(
        at stagingDirectoryURL: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(
            at: stagingDirectoryURL,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        do {
            try Data().write(
                to: stagingDirectoryURL.appendingPathComponent(
                    installStagingMarkerFileName
                ),
                options: .atomic
            )
        } catch {
            try? fileManager.removeItem(at: stagingDirectoryURL)
            throw error
        }
    }

    /// Whether a folder in Mods is one that mods are copied into before they are
    /// moved into place. It never counts as a mod.
    static func isStagingDirectory(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix(installStagingDirectoryPrefix)
            && UUID(uuidString: String(name.dropFirst(installStagingDirectoryPrefix.count))) != nil
    }

    private static func removeStagingDirectory(at url: URL, fileManager: FileManager) throws {
        try? fileManager.unlockItem(at: url)
        // The marker goes last. Without it, what is left wouldn't be removed later.
        for childURL in try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        where childURL.lastPathComponent != installStagingMarkerFileName {
            try fileManager.removeItem(at: childURL)
        }
        try fileManager.removeItem(at: url)
    }

    /// Leaves a folder that can't be removed, so the mods can still be read.
    static func removeAbandonedStagingDirectories(
        in modsDirectoryURL: URL,
        fileManager: FileManager
    ) throws {
        let children = try fileManager.contentsOfDirectory(
            at: modsDirectoryURL,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey
            ],
            options: []
        )
        for childURL in children where isStagingDirectory(childURL) {
            let childValues = try childURL.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            guard childValues.isDirectory == true,
                  childValues.isSymbolicLink != true
            else {
                continue
            }

            let markerURL = childURL.appendingPathComponent(
                installStagingMarkerFileName
            )
            let markerValues = try? markerURL.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
            )
            guard (markerValues?.isRegularFile == true
                    && markerValues?.isSymbolicLink != true)
            else {
                continue
            }
            do {
                try removeStagingDirectory(at: childURL, fileManager: fileManager)
            } catch {
                AppLog.scan.error("Removing \(childURL.lastPathComponent, privacy: .public) failed: \(error)")
            }
        }
    }

    private static func preserveUserConfig(
        from sourceModURL: URL,
        to destinationURL: URL,
        fileManager: FileManager
    ) -> ConfigPreservationOutcome {
        let sourceConfigURL = sourceModURL.appendingPathComponent(ModInfo.configFileName)
        guard fileManager.fileExists(atPath: sourceConfigURL.path) else {
            return .nothingToPreserve
        }

        let destinationConfigURL = destinationURL.appendingPathComponent(ModInfo.configFileName)
        let stagedConfigURL = destinationURL.appendingPathComponent(".seedbox-config-staging")
        try? fileManager.removeItem(at: stagedConfigURL)

        do {
            let configData = try BoundedFileReader.readRegularFile(
                at: sourceConfigURL,
                maximumByteCount: maximumPreservedConfigByteCount
            )
            try configData.write(to: stagedConfigURL, options: .atomic)
            if fileManager.fileExists(atPath: destinationConfigURL.path) {
                _ = try fileManager.replaceItemAt(destinationConfigURL, withItemAt: stagedConfigURL)
            } else {
                try fileManager.moveItem(at: stagedConfigURL, to: destinationConfigURL)
            }
            return .preserved
        } catch {
            try? fileManager.removeItem(at: stagedConfigURL)
            AppLog.scan.error("Carrying config.json forward failed for \(destinationURL.lastPathComponent): \(error)")
            return .failed
        }
    }
}
