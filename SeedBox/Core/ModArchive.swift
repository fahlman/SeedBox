import Darwin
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
        manifest?.name?.trimmedNonEmpty ?? enabledFolderName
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
    /// The folders that Seed Box moved here, by name. Someone can put another folder
    /// in the place of one, so the name alone doesn't tell. Nil until they are here.
    var folders: [String: SourceFileIdentity]?
    /// When the time until the cleanup deletes this container starts, if that
    /// isn't `date`.
    var retentionStartDate: Date?

    func isCopy(_ folderURL: URL) -> Bool {
        folders?[folderURL.lastPathComponent]?.matchesFile(at: folderURL) == true
    }
}

private final class CachedArchiveSummary {
    let signature: [String: Date]
    let summary: ModArchiveSummary

    init(signature: [String: Date], summary: ModArchiveSummary) {
        self.signature = signature
        self.summary = summary
    }
}

struct ModArchiveMovePlan {
    var containerURL: URL
    var operations: [FileMoveOperation]

    var destinationURLs: [URL] {
        operations.map(\.destinationURL)
    }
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
        let plan = try prepareArchiveMoves(
            for: sourceURLs,
            in: resolvedArchiveDirectory,
            reason: reason,
            date: date,
            fileManager: fileManager
        )
        try perform(plan, context: transactionContext, fileManager: fileManager)
        return plan.destinationURLs
    }

    /// Moves the plan's folders into the archive, and then does `otherMoves`. Does all
    /// of them or none.
    static func perform(
        _ plan: ModArchiveMovePlan?,
        then otherMoves: [FileMoveOperation] = [],
        context: FileMoveTransactionContext,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws {
        let movedFolders: [SourceFileIdentity]
        do {
            movedFolders = try FileMoveTransaction.perform(
                (plan?.operations ?? []) + otherMoves,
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
        if let plan {
            recordCopies(movedFolders, of: plan)
        }
    }

    /// Notes which folders are the copies, given in the plan's order. This comes after
    /// all moves worked. One to another disk makes a new folder, so the move has to
    /// tell which. A copy that isn't noted is never cleared, so a failure here loses
    /// nothing.
    static func recordCopies(_ folders: [SourceFileIdentity], of plan: ModArchiveMovePlan) {
        guard var info = containerInfo(for: plan.containerURL) else {
            return
        }
        info.folders = Dictionary(
            zip(plan.destinationURLs.map(\.lastPathComponent), folders),
            uniquingKeysWith: { first, _ in first }
        )
        replaceContainerInfo(with: info, in: plan.containerURL)
    }

    static func prepareArchiveMoves(
        for sourceURLs: [URL],
        in archiveDirectory: URL,
        reason: ModArchiveReason,
        date: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> ModArchiveMovePlan {
        guard !sourceURLs.isEmpty else {
            throw CocoaError(.fileWriteUnknown)
        }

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
                reason: reason.rawValue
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
    /// would be gone for good. So it deletes only the folders that a container's own
    /// record lists, as long as they are still the same ones. A copy that an
    /// interrupted move in another Mods folder needs stays too. While that can't be
    /// told, all of them stay.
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
        let (neededPaths, isComplete) = FileMoveTransaction.pathsNeededByOtherFolders(
            than: moveContext,
            fileManager: fileManager
        )
        guard isComplete else {
            return 0
        }

        let archivedContainers = try fileManager.contentsOfDirectory(
            at: archiveDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )

        var prunedCount = 0
        for containerURL in archivedContainers
        where isNonSymbolicDirectory(containerURL) {
            guard let info = containerInfo(for: containerURL),
                  info.retentionStartDate ?? info.date < cutoffDate
            else {
                continue
            }

            guard !FileMoveTransaction.isNeeded(containerURL, by: neededPaths) else {
                continue
            }

            var clearedNames: Set<String> = []
            // This checks each folder right before it deletes it.
            for folderURL in folderURLs(in: containerURL, fileManager: fileManager)
            where info.isCopy(folderURL) {
                try fileManager.removeItem(at: folderURL)
                clearedNames.insert(folderURL.lastPathComponent)
            }
            finishTakingCopies(clearedNames, from: containerURL, fileManager: fileManager)
            prunedCount += clearedNames.isEmpty ? 0 : 1
        }

        return prunedCount
    }

    /// Keeps an archive container for another full period from now. Its archive
    /// date stays. Does nothing for a folder without a record, which is never
    /// cleared.
    static func restartRetention(ofContainerAt containerURL: URL) throws {
        guard isNonSymbolicDirectory(containerURL),
              var info = containerInfo(for: containerURL)
        else {
            return
        }
        info.retentionStartDate = Date()
        try writeContainerInfo(info, in: containerURL)
    }

    static func restartRetention(
        ofContainersIn directoryURLs: [URL],
        fileManager: FileManager = .default
    ) throws {
        for directoryURL in directoryURLs where isNonSymbolicDirectory(directoryURL) {
            for url in try fileManager.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: nil
            ) {
                try restartRetention(ofContainerAt: url)
            }
        }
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
            let info = containerInfo(for: containerURL)
            let reason = info.flatMap { ModArchiveReason(rawValue: $0.reason) }
                ?? legacyArchiveReason(from: containerURL)
            let date = info?.date ?? legacyArchiveDate(for: containerURL)
            return folderURLs(in: containerURL, fileManager: fileManager).compactMap { folderURL -> ArchivedModInfo? in
                guard let manifestURL = ModManifestReader.findManifest(
                    in: folderURL,
                    fileManager: fileManager
                ) else {
                    return nil
                }

                return ArchivedModInfo(
                    url: folderURL,
                    containerURL: containerURL,
                    folderName: folderURL.lastPathComponent,
                    reason: reason,
                    archivedDate: date,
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
        // Only a copy can expire, not what someone put beside one.
        let retentionStartDates = signature.keys.compactMap { containerName -> Date? in
            let containerURL = archiveDirectory.appendingPathComponent(containerName, isDirectory: true)
            guard let info = containerInfo(for: containerURL),
                  folderURLs(in: containerURL, fileManager: fileManager).contains(where: info.isCopy)
            else {
                return nil
            }
            return info.retentionStartDate ?? info.date
        }

        let summary = ModArchiveSummary(
            archivedModCount: archivedMods.count,
            totalByteCount: totalByteCount,
            oldestArchiveDate: retentionStartDates.min(),
            newestArchiveDate: archivedMods.compactMap(\.archivedDate).max()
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

    static func currentMod(
        for archivedMod: ArchivedModInfo,
        in mods: [ModInfo]
    ) -> ModInfo? {
        mods.first { mod in
            archivedMod.matches(mod)
        }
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
            rmdir(containerURL.path)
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

    private static func replaceContainerInfo(with info: ArchiveContainerInfo, in containerURL: URL) {
        do {
            try writeContainerInfo(info, in: containerURL)
        } catch {
            AppLog.archive.error("Couldn't update an archive container's record: \(error)")
        }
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

    /// Call this after the copies with these names were taken out of an archive
    /// container. Deletes the container if it is empty now. If not, its record forgets
    /// those copies, so that nothing put in their place counts as one, not even the
    /// same folder. Callers check first that the container is inside the archive.
    static func finishTakingCopies(
        _ names: Set<String>,
        from containerURL: URL,
        fileManager: FileManager
    ) {
        guard !removeContainerIfEmpty(containerURL, fileManager: fileManager),
              !names.isEmpty,
              var info = containerInfo(for: containerURL),
              let folders = info.folders
        else {
            return
        }
        info.folders = folders.filter { !names.contains($0.key) }
        replaceContainerInfo(with: info, in: containerURL)
    }

    /// Deletes an archive container that holds nothing more than Seed Box's record and
    /// Finder's own file, and returns whether it did. Anything else may be someone's,
    /// also when it comes just now. So this deletes those two files by themselves, and
    /// then the folder only if it is empty.
    @discardableResult
    private static func removeContainerIfEmpty(_ containerURL: URL, fileManager: FileManager) -> Bool {
        guard let children = try? fileManager.contentsOfDirectory(
            at: containerURL,
            includingPropertiesForKeys: nil
        ),
        children.allSatisfy(isContainerMetadata)
        else {
            return false
        }

        for child in children {
            unlink(child.path)
        }
        return rmdir(containerURL.path) == 0
    }

    private static func isContainerMetadata(_ url: URL) -> Bool {
        switch url.lastPathComponent {
        case containerInfoFileName:
            containerInfo(for: url.deletingLastPathComponent()) != nil
        case ".DS_Store":
            regularFile(at: url) != nil
        default:
            false
        }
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
        if let archivedUniqueID = manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID,
           let modUniqueID = mod.manifest?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID {
            return archivedUniqueID == modUniqueID
        }

        return enabledFolderName.normalizedFolderToken == mod.enabledFolderName.normalizedFolderToken
    }
}
