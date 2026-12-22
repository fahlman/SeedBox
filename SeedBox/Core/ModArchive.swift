import Foundation

enum ModArchiveReason: String, Sendable {
    case deleted
    case updated
}

struct ArchivedModInfo: Identifiable, Equatable, Sendable {
    var id: String { url.path }
    var url: URL
    var containerURL: URL
    var folderName: String
    var reason: ModArchiveReason?
    var archivedDate: Date?
    var manifest: ModManifest?

    /// The mod's manifest and settings files, for Quick Look. Each is nil
    /// unless the archive holds it as a regular file, because a symbolic link
    /// could show something outside the archive.
    var manifestFileURL: URL?
    var configFileURL: URL?

    var enabledFolderName: String {
        folderName.trimmingPrefix(Character("."))
    }

    var displayName: String {
        manifest?.displayName ?? enabledFolderName
    }

    var versionText: String {
        manifest?.version?.trimmedNonEmpty ?? AppStrings.Mods.unknownVersion
    }
}

/// Sidecar metadata written into each archive container. The container's
/// folder name carries the same information for human readers; this file is
/// the canonical machine-readable copy.
private struct ArchiveContainerInfo: Codable {
    var date: Date
    var reason: String
    /// The folders that Seed Box moved here. Records from before Seed Box kept
    /// their names don't have it.
    var folderNames: [String]?
}

private final class CachedArchiveSummary {
    let signature: [String: Date]
    let summary: ModArchiveSummary

    init(signature: [String: Date], summary: ModArchiveSummary) {
        self.signature = signature
        self.summary = summary
    }
}

private struct ModArchiveMovePlan {
    var containerURL: URL
    var operations: [FileMoveOperation]
}

enum ModArchive {
    static let retentionInterval: TimeInterval = 30 * 24 * 60 * 60
    static let containerInfoFileName = "Archive Info.plist"
    private static let maximumContainerInfoByteCount = 1_024 * 1_024

    // NSCache is documented thread-safe. Archiving, restoring, and pruning
    // all change a container's modification date or the container list, which
    // changes the signature and invalidates the entry.
    nonisolated(unsafe) private static let summaryCache: NSCache<NSString, CachedArchiveSummary> = {
        let cache = NSCache<NSString, CachedArchiveSummary>()
        cache.countLimit = 8
        return cache
    }()

    static func archive(
        _ sourceURL: URL,
        into install: StardewInstall,
        archiveDirectory: URL? = nil,
        reason: ModArchiveReason,
        date: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> URL {
        guard let archivedURL = try archive(
            [sourceURL],
            into: install,
            archiveDirectory: archiveDirectory,
            reason: reason,
            date: date,
            fileManager: fileManager
        ).first else {
            throw CocoaError(.fileWriteUnknown)
        }
        return archivedURL
    }

    static func archive(
        _ sourceURLs: [URL],
        into install: StardewInstall,
        archiveDirectory: URL? = nil,
        reason: ModArchiveReason,
        date: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> [URL] {
        guard !sourceURLs.isEmpty else {
            return []
        }

        let resolvedArchiveDirectory = archiveDirectory ?? install.archivedModsDirectoryURL
        let transactionContext = install.fileMoveTransactionContext(
            archiveDirectory: resolvedArchiveDirectory
        )
        try FileMoveTransaction.recoverIfNeeded(
            context: transactionContext,
            fileManager: fileManager
        )
        let archivedURLs = try archive(
            sourceURLs,
            thenPerforming: [],
            in: resolvedArchiveDirectory,
            reason: reason,
            date: date,
            context: transactionContext,
            fileManager: fileManager
        )
        return sourceURLs.compactMap { archivedURLs[$0] }
    }

    /// Archives the folders at `sourceURLs`, then makes `moves`, which can put
    /// other folders in their place. If any of it fails, every folder goes back.
    ///
    /// Returns where each of `sourceURLs` went. Call
    /// `FileMoveTransaction.recoverIfNeeded` before working out the moves.
    static func archive(
        _ sourceURLs: [URL],
        thenPerforming moves: [FileMoveOperation],
        in archiveDirectory: URL,
        reason: ModArchiveReason,
        date: Date = Date(),
        context: FileMoveTransactionContext,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws -> [URL: URL] {
        let plan = try sourceURLs.isEmpty ? nil : prepareArchiveMoves(
            for: sourceURLs,
            in: archiveDirectory,
            reason: reason,
            date: date,
            fileManager: fileManager
        )
        let archiveMoves = plan?.operations ?? []
        do {
            try FileMoveTransaction.perform(
                archiveMoves + moves,
                context: context,
                fileManager: fileManager,
                moveItem: moveItem
            )
        } catch {
            if let plan {
                removeContainerIfEmpty(plan.containerURL, fileManager: fileManager)
            }
            throw error
        }
        return Dictionary(
            uniqueKeysWithValues: archiveMoves.map { ($0.sourceURL, $0.destinationURL) }
        )
    }

    private static func prepareArchiveMoves(
        for sourceURLs: [URL],
        in archiveDirectory: URL,
        reason: ModArchiveReason,
        date: Date,
        fileManager: FileManager
    ) throws -> ModArchiveMovePlan {
        try prepareArchiveDirectory(archiveDirectory, fileManager: fileManager)
        let containerURL = archiveDirectory.appendingPathComponent(
            containerName(reason: reason, date: date),
            isDirectory: true
        )
        var reservedPaths: Set<String> = [
            containerURL.appendingPathComponent(containerInfoFileName).path
        ]
        let operations = sourceURLs.map { sourceURL in
            let destinationURL = uniqueDestinationURL(
                in: containerURL,
                named: sourceURL.lastPathComponent,
                reservedPaths: &reservedPaths,
                fileManager: fileManager
            )
            return FileMoveOperation(
                sourceURL: sourceURL,
                destinationURL: destinationURL
            )
        }
        try createArchiveContainer(
            at: containerURL,
            info: ArchiveContainerInfo(
                date: date,
                reason: reason.rawValue,
                folderNames: operations.map(\.destinationURL.lastPathComponent)
            ),
            fileManager: fileManager
        )
        return ModArchiveMovePlan(
            containerURL: containerURL,
            operations: operations
        )
    }

    /// Deletes the archived copies from before `cutoffDate`, and returns how many
    /// containers they were in. Someone can add their own files in Finder, and they
    /// would be gone for good. So a folder without an archive date stays, and so does
    /// whatever is beside a copy. The exception is a mod beside a copy whose record
    /// doesn't name its folders, because nothing tells the two apart. A copy that
    /// someone locked stays, and so does one that an interrupted move in another Mods
    /// folder needs. One that can't be deleted is reported after the others are gone.
    static func pruneExpiredArchives(
        in install: StardewInstall,
        archiveDirectory: URL? = nil,
        olderThan cutoffDate: Date = Date().addingTimeInterval(-retentionInterval),
        fileManager: FileManager = .default
    ) throws -> Int {
        let archiveDirectory = archiveDirectory ?? install.archivedModsDirectoryURL
        guard isNonSymbolicDirectory(archiveDirectory) else {
            return 0
        }
        // Undoing the move needs access to the Mods folder, which this doesn't
        // have, and may need an archived mod that looks expired.
        let moveContext = install.fileMoveTransactionContext(archiveDirectory: archiveDirectory)
        try FileMoveTransaction.requireNoPendingUndo(context: moveContext)
        let neededPaths = FileMoveTransaction.pathsNeededByOtherFolders(
            than: moveContext,
            fileManager: fileManager
        )

        let archivedContainers = try fileManager.contentsOfDirectory(
            at: archiveDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )

        var prunedCount = 0
        var firstError: (any Error)?
        for containerURL in archivedContainers
        where isNonSymbolicDirectory(containerURL) {
            guard let archiveDate = archiveDate(for: containerURL), archiveDate < cutoffDate else {
                continue
            }

            guard !FileMoveTransaction.isNeeded(containerURL, by: neededPaths),
                  !fileManager.isLocked(at: containerURL)
            else {
                continue
            }

            do {
                let folderURLs = archivedFolderURLs(in: containerURL, fileManager: fileManager)
                for folderURL in folderURLs {
                    try fileManager.unlockItem(at: folderURL)
                    try fileManager.removeItem(at: folderURL)
                }
                removeContainerIfEmpty(containerURL, fileManager: fileManager)
                prunedCount += folderURLs.isEmpty ? 0 : 1
            } catch {
                firstError = firstError ?? error
            }
        }

        if let firstError {
            throw firstError
        }
        return prunedCount
    }

    static func archivedMods(
        in archiveDirectory: URL,
        fileManager: FileManager = .default
    ) throws -> [ArchivedModInfo] {
        guard isNonSymbolicDirectory(archiveDirectory) else {
            return []
        }
        let containers = try fileManager.contentsOfDirectory(
            at: archiveDirectory,
            includingPropertiesForKeys: [
                .creationDateKey,
                .contentModificationDateKey,
                .isDirectoryKey,
                .isSymbolicLinkKey
            ],
            options: [.skipsHiddenFiles]
        )
        .filter(isNonSymbolicDirectory)

        let archivedMods = containers.flatMap { containerURL in
            modFolders(in: containerURL, fileManager: fileManager).map { modURL, manifestURL in
                ArchivedModInfo(
                    url: modURL,
                    containerURL: containerURL,
                    folderName: modURL.lastPathComponent,
                    reason: archiveReason(from: containerURL),
                    archivedDate: archiveDate(for: containerURL),
                    manifest: ModManifestReader.loadManifest(at: manifestURL),
                    manifestFileURL: regularFile(at: manifestURL),
                    configFileURL: regularFile(
                        at: manifestURL.deletingLastPathComponent()
                            .appendingPathComponent(ModInfo.configFileName)
                    )
                )
            }
        }

        return archivedMods.sorted { lhs, rhs in
            switch (lhs.archivedDate, rhs.archivedDate) {
            case (.some(let lhsDate), .some(let rhsDate)) where lhsDate != rhsDate:
                return lhsDate > rhsDate
            default:
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
        }
    }

    /// The mods in an archive container, each with its first manifest.
    private static func modFolders(
        in containerURL: URL,
        fileManager: FileManager
    ) -> [(url: URL, manifestURL: URL)] {
        folderURLs(in: containerURL, fileManager: fileManager).compactMap { folderURL in
            ModManifestReader.findManifest(in: folderURL, fileManager: fileManager).map {
                (url: folderURL, manifestURL: $0)
            }
        }
    }

    /// The folders in an archive container that Seed Box moved there. If its
    /// record doesn't name them, they are the mods in it.
    private static func archivedFolderURLs(in containerURL: URL, fileManager: FileManager) -> [URL] {
        guard let folderNames = containerInfo(for: containerURL)?.folderNames else {
            return modFolders(in: containerURL, fileManager: fileManager).map(\.url)
        }
        // Only looks among the folders that are there, so a damaged record can't
        // name one somewhere else.
        return folderURLs(in: containerURL, fileManager: fileManager).filter {
            folderNames.contains($0.lastPathComponent)
        }
    }

    private static func folderURLs(in containerURL: URL, fileManager: FileManager) -> [URL] {
        // A mod that was off when it was archived has a hidden folder.
        let childURLs = try? fileManager.contentsOfDirectory(
            at: containerURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        return (childURLs ?? []).filter(isNonSymbolicDirectory)
    }

    static func summary(
        in archiveDirectory: URL,
        fileManager: FileManager = .default
    ) throws -> ModArchiveSummary {
        guard isNonSymbolicDirectory(archiveDirectory) else {
            return ModArchiveSummary()
        }
        // The deep byte-count walk runs on every state refresh, so it's
        // skipped whenever the shallow container signature is unchanged.
        let signature = containerSignature(in: archiveDirectory, fileManager: fileManager)
        let cacheKey = archiveDirectory.standardizedFileURL.path as NSString
        if let cached = summaryCache.object(forKey: cacheKey),
           cached.signature == signature {
            return cached.summary
        }

        let archivedMods = try archivedMods(in: archiveDirectory, fileManager: fileManager)
        let totalByteCount = try byteCount(of: archiveDirectory, fileManager: fileManager)
        let dates = archivedMods.compactMap(\.archivedDate)

        let summary = ModArchiveSummary(
            archivedModCount: archivedMods.count,
            totalByteCount: totalByteCount,
            oldestArchiveDate: dates.min(),
            newestArchiveDate: dates.max()
        )
        summaryCache.setObject(
            CachedArchiveSummary(signature: signature, summary: summary),
            forKey: cacheKey
        )
        return summary
    }

    /// A cheap shallow fingerprint of the archive: each container's name and
    /// modification date. Manual edits deep inside an archived mod won't
    /// change it, which is acceptable for display-only totals.
    private static func containerSignature(
        in archiveDirectory: URL,
        fileManager: FileManager
    ) -> [String: Date] {
        let children = (try? fileManager.contentsOfDirectory(
            at: archiveDirectory,
            includingPropertiesForKeys: [
                .contentModificationDateKey,
                .isDirectoryKey,
                .isSymbolicLinkKey
            ],
            options: [.skipsHiddenFiles]
        )) ?? []

        var signature: [String: Date] = [:]
        for childURL in children where isNonSymbolicDirectory(childURL) {
            let values = try? childURL.resourceValues(forKeys: [.contentModificationDateKey])
            signature[childURL.lastPathComponent] = values?.contentModificationDate ?? .distantPast
        }
        return signature
    }

    static func previousVersion(
        for mod: ModInfo,
        in archivedMods: [ArchivedModInfo]
    ) -> ArchivedModInfo? {
        archivedVersions(for: mod, in: archivedMods).first
    }

    static func archivedVersions(
        for mod: ModInfo,
        in archivedMods: [ArchivedModInfo]
    ) -> [ArchivedModInfo] {
        archivedMods.filter { archivedMod in
            archivedMod.matches(mod)
        }
    }

    /// The installed copy that restoring `archivedMod` replaces: one with the same
    /// ID before one that only has the same folder name.
    static func currentMod(
        for archivedMod: ArchivedModInfo,
        in mods: [ModInfo]
    ) -> ModInfo? {
        let matches = mods.filter { archivedMod.matches($0) }
        let sameID = matches.filter { mod in
            mod.manifest?.normalizedUniqueID != nil
                && mod.manifest?.normalizedUniqueID == archivedMod.manifest?.normalizedUniqueID
        }
        return sameID.copyInUse ?? matches.copyInUse
    }

    private static func containerName(reason: ModArchiveReason, date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withDashSeparatorInDate,
            .withColonSeparatorInTime
        ]
        let timestamp = formatter.string(from: date)
            .replacingOccurrences(of: ":", with: "-")
        return "\(timestamp)-\(UUID().uuidString)-\(reason.rawValue)"
    }

    private static func prepareArchiveDirectory(
        _ archiveDirectory: URL,
        fileManager: FileManager
    ) throws {
        if !fileManager.fileExists(atPath: archiveDirectory.path) {
            try fileManager.createDirectory(
                at: archiveDirectory,
                withIntermediateDirectories: true
            )
        }
        let values = try archiveDirectory.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        guard values.isSymbolicLink != true else {
            throw FileMoveTransactionSecurityError.symbolicLinkEndpoint
        }
        guard values.isDirectory == true else {
            throw FileMoveTransactionSecurityError.nonDirectoryEndpoint
        }
    }

    private static func createArchiveContainer(
        at containerURL: URL,
        info: ArchiveContainerInfo,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(
            at: containerURL,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )

        do {
            try writeContainerInfo(info, in: containerURL)
        } catch {
            try? fileManager.removeItem(at: containerURL)
            throw error
        }
    }

    private static func writeContainerInfo(
        _ info: ArchiveContainerInfo,
        in containerURL: URL
    ) throws {
        let infoURL = containerURL.appendingPathComponent(containerInfoFileName)
        try PropertyListEncoder().encode(info).write(to: infoURL, options: .atomic)
    }

    private static func containerInfo(for containerURL: URL) -> ArchiveContainerInfo? {
        let infoURL = containerURL.appendingPathComponent(containerInfoFileName)
        guard let data = try? BoundedFileReader.readRegularFile(
            at: infoURL,
            maximumByteCount: maximumContainerInfoByteCount
        ) else {
            // Normal for containers created before the sidecar existed.
            return nil
        }

        do {
            return try PropertyListDecoder().decode(ArchiveContainerInfo.self, from: data)
        } catch {
            AppLog.archive.error("Archive metadata sidecar exists but couldn't be decoded: \(error)")
            return nil
        }
    }

    private static func archiveReason(from containerURL: URL) -> ModArchiveReason? {
        if let info = containerInfo(for: containerURL),
           let reason = ModArchiveReason(rawValue: info.reason) {
            return reason
        }

        return legacyArchiveReason(from: containerURL)
    }

    private static func archiveDate(for containerURL: URL) -> Date? {
        if let info = containerInfo(for: containerURL) {
            return info.date
        }

        return legacyArchiveDate(for: containerURL)
    }

    // Containers created before the sidecar existed carry their metadata only
    // in the folder name.
    private static func legacyArchiveReason(from containerURL: URL) -> ModArchiveReason? {
        let suffix = containerURL.lastPathComponent.split(separator: "-").last.map(String.init)
        return suffix.flatMap(ModArchiveReason.init(rawValue:))
    }

    private static func legacyArchiveDate(for containerURL: URL) -> Date? {
        let containerName = containerURL.lastPathComponent
        guard let reason = legacyArchiveReason(from: containerURL) else {
            return nil
        }

        let suffix = "-\(reason.rawValue)"
        guard containerName.hasSuffix(suffix) else {
            return nil
        }

        var dateString = String(containerName.dropLast(suffix.count))
        if dateString.count > 37 {
            let possibleUUID = String(dateString.suffix(36))
            let separatorIndex = dateString.index(
                dateString.endIndex,
                offsetBy: -37
            )
            if dateString[separatorIndex] == "-",
               UUID(uuidString: possibleUUID) != nil {
                dateString.removeLast(37)
            }
        }
        let timestamp = dateString.replacingOccurrences(
            of: #"T(\d{2})-(\d{2})-(\d{2})Z"#,
            with: "T$1:$2:$3Z",
            options: .regularExpression
        )
        return ISO8601DateFormatter().date(from: timestamp)
    }

    private static func uniqueDestinationURL(
        in directoryURL: URL,
        named preferredName: String,
        reservedPaths: inout Set<String>,
        fileManager: FileManager
    ) -> URL {
        let baseURL = directoryURL.appendingPathComponent(preferredName, isDirectory: true)
        if !fileManager.fileExists(atPath: baseURL.path),
           reservedPaths.insert(baseURL.path).inserted {
            return baseURL
        }

        for index in 2...Int.max {
            let candidateURL = directoryURL.appendingPathComponent(
                "\(preferredName) \(index)",
                isDirectory: true
            )
            if !fileManager.fileExists(atPath: candidateURL.path),
               reservedPaths.insert(candidateURL.path).inserted {
                return candidateURL
            }
        }

        let fallbackURL = directoryURL.appendingPathComponent(
            "\(preferredName) \(UUID().uuidString)",
            isDirectory: true
        )
        reservedPaths.insert(fallbackURL.path)
        return fallbackURL
    }

    /// Deletes an archive container that holds nothing more than its metadata file
    /// and Finder's own. Any other file may be someone's, and keeps it. Callers
    /// check first that the container is inside the archive.
    static func removeContainerIfEmpty(
        _ containerURL: URL,
        fileManager: FileManager
    ) {
        guard let children = try? fileManager.contentsOfDirectory(
            at: containerURL,
            includingPropertiesForKeys: nil
        ),
        children.allSatisfy({ [containerInfoFileName, ".DS_Store"].contains($0.lastPathComponent) })
        else {
            return
        }

        try? fileManager.removeItem(at: containerURL)
    }

    private static func byteCount(
        of url: URL,
        fileManager: FileManager
    ) throws -> Int64 {
        var totalByteCount: Int64 = 0
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .totalFileAllocatedSizeKey,
                .fileAllocatedSizeKey
            ]
        ) else {
            return totalByteCount
        }

        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(
                forKeys: [
                    .isRegularFileKey,
                    .isSymbolicLinkKey,
                    .totalFileAllocatedSizeKey,
                    .fileAllocatedSizeKey
                ]
            )
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            guard values.isRegularFile == true else {
                continue
            }

            totalByteCount += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }

        return totalByteCount
    }

    private static func isNonSymbolicDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        ) else {
            return false
        }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private static func regularFile(at url: URL) -> URL? {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values?.isRegularFile == true && values?.isSymbolicLink != true ? url : nil
    }
}

private extension ArchivedModInfo {
    func matches(_ mod: ModInfo) -> Bool {
        if let archivedUniqueID = manifest?.normalizedUniqueID,
           let modUniqueID = mod.manifest?.normalizedUniqueID {
            return archivedUniqueID == modUniqueID
        }

        return enabledFolderName.normalizedFolderToken == mod.enabledFolderName.normalizedFolderToken
    }
}
