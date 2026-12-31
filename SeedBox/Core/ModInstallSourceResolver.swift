import Foundation
import ZIPFoundation

struct ModInstallSource {
    var candidates: [ModInstallCandidate]
    /// What the chosen file or folder held right before `candidates` were read.
    var snapshot: SourceSnapshot?
    var temporaryExtractionDirectory: URL?
    var resourceUsage: ModImportResourceUsage
}

struct ModInstallCandidate {
    var sourceURL: URL
    var destinationFolderName: String
    var manifest: ModManifest?
}

enum ModInstallSourceResolver {
    private static let maximumInstallSearchDepth = 8

    static func resolveAll(
        from sourceURLs: [URL],
        temporaryDirectory: URL,
        sourceLimits: ModArchiveExtractionLimits = .standard,
        selectionLimits: ModImportSelectionLimits = .standard,
        fileManager: FileManager = .default
    ) throws -> [ModInstallSource] {
        guard sourceURLs.count <= selectionLimits.maximumSourceCount else {
            throw ModArchiveExtractionError.tooManySources(
                limit: selectionLimits.maximumSourceCount
            )
        }

        ModImportSecurity.removeAbandonedExtractionDirectories(
            in: temporaryDirectory,
            fileManager: fileManager
        )

        var resolvedSources: [ModInstallSource] = []
        var totalUsage = ModImportResourceUsage(entryCount: 0, totalByteCount: 0)
        var shouldRemoveExtractionDirectories = true
        defer {
            if shouldRemoveExtractionDirectories {
                for directoryURL in resolvedSources.compactMap(
                    \.temporaryExtractionDirectory
                ) {
                    try? fileManager.removeItem(at: directoryURL)
                }
            }
        }

        for sourceURL in sourceURLs {
            let resolvedSource = try resolveSource(
                from: sourceURL,
                temporaryDirectory: temporaryDirectory,
                limits: sourceLimits,
                fileManager: fileManager
            )
            resolvedSources.append(resolvedSource)
            totalUsage.add(resolvedSource.resourceUsage)

            guard totalUsage.entryCount <= selectionLimits.maximumEntryCount else {
                throw ModArchiveExtractionError.selectionHasTooManyEntries(
                    limit: selectionLimits.maximumEntryCount
                )
            }
            guard totalUsage.totalByteCount <= selectionLimits.maximumTotalByteCount else {
                throw ModArchiveExtractionError.selectionExpandsTooLarge(
                    limitByteCount: selectionLimits.maximumTotalByteCount
                )
            }
        }

        shouldRemoveExtractionDirectories = false
        return resolvedSources
    }

    static func resolve(
        from sourceURL: URL,
        temporaryDirectory: URL,
        limits: ModArchiveExtractionLimits = .standard,
        fileManager: FileManager = .default
    ) throws -> ModInstallSource {
        ModImportSecurity.removeAbandonedExtractionDirectories(
            in: temporaryDirectory,
            fileManager: fileManager
        )
        return try resolveSource(
            from: sourceURL,
            temporaryDirectory: temporaryDirectory,
            limits: limits,
            fileManager: fileManager
        )
    }

    private static func resolveSource(
        from sourceURL: URL,
        temporaryDirectory: URL,
        limits: ModArchiveExtractionLimits,
        fileManager: FileManager
    ) throws -> ModInstallSource {
        guard sourceURL.pathExtension.lowercased() == "zip" else {
            guard fileManager.directoryExists(at: sourceURL) else {
                return ModInstallSource(
                    candidates: [],
                    temporaryExtractionDirectory: nil,
                    resourceUsage: ModImportResourceUsage(
                        entryCount: 0,
                        totalByteCount: 0
                    )
                )
            }

            let usage = try ModImportSecurity.validateImportTree(
                at: sourceURL,
                limits: limits,
                fileManager: fileManager
            )
            let snapshot = SourceSnapshot(url: sourceURL, fileManager: fileManager)
            return ModInstallSource(
                candidates: try installCandidates(
                    from: sourceURL,
                    fileManager: fileManager
                ),
                snapshot: snapshot,
                temporaryExtractionDirectory: nil,
                resourceUsage: usage
            )
        }

        let snapshot = SourceSnapshot(url: sourceURL, fileManager: fileManager)
        let declaredUsage = try ModImportSecurity.validateArchive(
            at: sourceURL,
            limits: limits
        )
        try ModImportSecurity.validateAvailableCapacity(
            for: declaredUsage.totalByteCount,
            sourceURL: sourceURL,
            destinationDirectoryURL: temporaryDirectory,
            limits: limits
        )

        let temporaryExtractionDirectory = try SecureTemporaryWorkspace.create(
            in: temporaryDirectory,
            prefix: ModImportSecurity.extractionDirectoryPrefix,
            markerFileName: ModImportSecurity.extractionMarkerFileName,
            fileManager: fileManager
        )
        // A mod at the top of a ZIP takes the ZIP's name. Unpacking into a folder
        // with that name lets the preview and the install both read it from there.
        let extractionDirectory = temporaryExtractionDirectory
            .appendingPathComponent(
                sourceURL.deletingPathExtension().lastPathComponent,
                isDirectory: true
            )
        try fileManager.createDirectory(
            at: extractionDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )

        do {
            try fileManager.unzipItem(at: sourceURL, to: extractionDirectory)
            let actualUsage = try ModImportSecurity.validateImportTree(
                at: extractionDirectory,
                limits: limits,
                fileManager: fileManager
            )
            return ModInstallSource(
                candidates: try installCandidates(
                    from: extractionDirectory,
                    fileManager: fileManager
                ),
                snapshot: snapshot,
                temporaryExtractionDirectory: temporaryExtractionDirectory,
                resourceUsage: ModImportResourceUsage(
                    entryCount: max(declaredUsage.entryCount, actualUsage.entryCount),
                    totalByteCount: max(
                        declaredUsage.totalByteCount,
                        actualUsage.totalByteCount
                    )
                )
            )
        } catch {
            try? fileManager.removeItem(at: temporaryExtractionDirectory)
            throw error
        }
    }

    private static func installCandidates(
        from sourceURL: URL,
        fileManager: FileManager
    ) throws -> [ModInstallCandidate] {
        guard fileManager.directoryExists(at: sourceURL) else {
            return []
        }

        if try directoryContainsSafeManifest(sourceURL, fileManager: fileManager) {
            return [
                ModInstallCandidate(
                    sourceURL: sourceURL,
                    destinationFolderName: sourceURL.lastPathComponent,
                    manifest: ModManifestReader.loadManifest(
                        at: sourceURL.appendingPathComponent(ModManifestReader.fileName)
                    )
                )
            ]
        }

        return try nestedInstallCandidates(
            in: sourceURL,
            remainingDepth: maximumInstallSearchDepth,
            fileManager: fileManager
        )
    }

    private static func nestedInstallCandidates(
        in directoryURL: URL,
        remainingDepth: Int,
        fileManager: FileManager
    ) throws -> [ModInstallCandidate] {
        guard remainingDepth > 0 else {
            return []
        }

        let children = try directoryChildren(in: directoryURL, fileManager: fileManager)
        return try children.flatMap { childURL -> [ModInstallCandidate] in
            let values = try childURL.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            guard values.isSymbolicLink != true else {
                throw ModArchiveExtractionError.symbolicLinkNotAllowed(childURL)
            }
            guard values.isDirectory == true,
                  !shouldSkipInstallSearchDirectory(childURL)
            else {
                return []
            }

            if try directoryContainsSafeManifest(childURL, fileManager: fileManager) {
                return [
                    ModInstallCandidate(
                        sourceURL: childURL,
                        destinationFolderName: childURL.lastPathComponent,
                        manifest: ModManifestReader.loadManifest(
                            at: childURL.appendingPathComponent(
                                ModManifestReader.fileName
                            )
                        )
                    )
                ]
            }

            return try nestedInstallCandidates(
                in: childURL,
                remainingDepth: remainingDepth - 1,
                fileManager: fileManager
            )
        }
    }

    /// Whether a chosen folder holds nothing but mods. A file, such as a ZIP, is
    /// one download, whatever is in it.
    static func holdsOnlyMods(
        at sourceURL: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard fileManager.directoryExists(at: sourceURL) else {
            return true
        }

        return (try? directoryHoldsOnlyMods(
            sourceURL,
            remainingDepth: maximumInstallSearchDepth,
            fileManager: fileManager
        )) ?? false
    }

    private static func directoryHoldsOnlyMods(
        _ directoryURL: URL,
        remainingDepth: Int,
        fileManager: FileManager
    ) throws -> Bool {
        if try directoryContainsSafeManifest(directoryURL, fileManager: fileManager) {
            return true
        }

        let systemItemNames: Set<String> = [".DS_Store", "__MACOSX"]
        return try directoryChildren(in: directoryURL, fileManager: fileManager)
            .filter { !systemItemNames.contains($0.lastPathComponent) }
            .allSatisfy { childURL in
                try remainingDepth > 0
                    && childURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
                    && directoryHoldsOnlyMods(
                        childURL,
                        remainingDepth: remainingDepth - 1,
                        fileManager: fileManager
                    )
            }
    }

    private static func directoryContainsSafeManifest(
        _ directoryURL: URL,
        fileManager: FileManager
    ) throws -> Bool {
        let manifestURL = directoryURL.appendingPathComponent(ModManifestReader.fileName)
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            return false
        }

        let values = try manifestURL.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        guard values.isSymbolicLink != true else {
            throw ModArchiveExtractionError.symbolicLinkNotAllowed(manifestURL)
        }
        guard values.isRegularFile == true else {
            throw ModArchiveExtractionError.unsupportedFileType(manifestURL)
        }
        return true
    }

    private static func directoryChildren(
        in directoryURL: URL,
        fileManager: FileManager
    ) throws -> [URL] {
        try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        )
        .sorted {
            $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending
        }
    }

    private static func shouldSkipInstallSearchDirectory(_ directoryURL: URL) -> Bool {
        switch directoryURL.lastPathComponent {
        case "__MACOSX", ".git", ".hg", ".svn":
            return true
        default:
            return false
        }
    }
}
