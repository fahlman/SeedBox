import Darwin
import Foundation

struct FileMoveOperation: Codable, Equatable, Sendable {
    var sourceURL: URL
    var destinationURL: URL
}

struct FileMoveTransactionContext: Equatable, Sendable {
    static let journalNamePrefix = "file-move-"

    let journalDirectoryURL: URL
    let allowedRootPaths: [String]
    let journalURL: URL

    init(journalDirectoryURL: URL, allowedRootURLs: [URL]) {
        precondition(!allowedRootURLs.isEmpty)

        self.journalDirectoryURL = journalDirectoryURL
            .standardizedFileURL
        allowedRootPaths = Array(
            Set(allowedRootURLs.map {
                FileMoveTransaction.canonicalPathResolvingExistingAncestor(for: $0)
            })
        )
        .sorted()

        let identity = StableDigest.sha256Hex(components: allowedRootPaths)
        journalURL = self.journalDirectoryURL
            .appendingPathComponent("\(Self.journalNamePrefix)\(identity).plist", isDirectory: false)
    }
}

struct FileMoveTransactionError: Error, LocalizedError, Sendable {
    var primaryErrorDescription: String
    var rollbackErrorDescriptions: [String]

    var errorDescription: String? {
        guard !rollbackErrorDescriptions.isEmpty else {
            return primaryErrorDescription
        }

        return [
            primaryErrorDescription,
            String(localized: "Seed Box could not completely restore the previous folder state:"),
            rollbackErrorDescriptions.joined(separator: "\n")
        ]
        .joined(separator: "\n")
    }
}

enum FileMoveTransactionSecurityError: Error, Equatable, LocalizedError, Sendable {
    case invalidJournal
    case journalTooLarge
    case tooManyOperations
    case rootsDoNotMatch
    case operationOutsideApprovedFolders
    case symbolicLinkEndpoint
    case nonDirectoryEndpoint
    case fileIdentityChanged

    var errorDescription: String? {
        switch self {
        case .invalidJournal:
            String(localized: "Seed Box found an invalid interrupted file operation.")
        case .journalTooLarge:
            String(localized: "Seed Box refused an unexpectedly large interrupted file operation.")
        case .tooManyOperations:
            String(localized: "Seed Box refused an interrupted file operation with too many changes.")
        case .rootsDoNotMatch:
            String(localized: "Seed Box refused an interrupted file operation for a different Mods folder.")
        case .operationOutsideApprovedFolders:
            String(localized: "Seed Box refused a file operation outside its approved Mods and archive folders.")
        case .symbolicLinkEndpoint:
            String(localized: "Seed Box refused a file operation through a symbolic link.")
        case .nonDirectoryEndpoint:
            String(localized: "Seed Box refused a file operation that did not reference a mod folder.")
        case .fileIdentityChanged:
            String(localized: "Seed Box stopped because a mod folder changed during the file operation.")
        }
    }
}

/// An interrupted move that Seed Box couldn't fully undo.
enum InterruptedMoveError: Error, Equatable, LocalizedError, Sendable {
    /// These folders are as the interruption left them.
    case couldNotUndo(folderPaths: [String])
    /// The record of the move is damaged or names a folder it must not.
    case unusableRecord
    case undoPending
    /// Undoing a move in another Mods folder may need this archived mod.
    case neededByOtherFolder(modName: String)

    var errorDescription: String? {
        switch self {
        case .couldNotUndo(let folderPaths):
            AppStrings.Errors.interruptedMoveCouldNotBeUndone(folderPaths: folderPaths)
        case .unusableRecord:
            AppStrings.Errors.interruptedMoveRecordUnusable
        case .undoPending:
            AppStrings.Errors.interruptedMoveMustBeUndoneFirst
        case .neededByOtherFolder(let modName):
            AppStrings.Errors.interruptedMoveInAnotherFolderNeeds(modName)
        }
    }
}

enum FileMoveTransaction {
    private static let schemaVersion = 3
    private static let maximumJournalByteCount = 4 * 1024 * 1024
    private static let maximumOperationCount = 10_000

    private struct Journal: Codable {
        var schemaVersion: Int
        var allowedRootPaths: [String]
        var operations: [JournalOperation]
    }

    private struct JournalOperation: Codable {
        var operation: FileMoveOperation
        var sourceIdentity: SourceFileIdentity
        var preservesFileIdentity: Bool
    }

    static func perform(
        _ requestedOperations: [FileMoveOperation],
        context: FileMoveTransactionContext,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws {
        guard !requestedOperations.isEmpty else {
            return
        }

        try prepareJournalDirectory(context.journalDirectoryURL, fileManager: fileManager)
        try recoverIfNeeded(
            context: context,
            fileManager: fileManager,
            moveItem: moveItem
        )

        let operations = requestedOperations.map {
            FileMoveOperation(
                sourceURL: $0.sourceURL.standardizedFileURL,
                destinationURL: $0.destinationURL.standardizedFileURL
            )
        }
        try validateSecurityBoundary(
            operations,
            context: context,
            fileManager: fileManager
        )
        try preflight(operations, fileManager: fileManager)
        let journalOperations = try operations.map { operation in
            guard let sourceIdentity = SourceFileIdentity(url: operation.sourceURL) else {
                throw FileMoveTransactionSecurityError.fileIdentityChanged
            }
            return JournalOperation(
                operation: operation,
                sourceIdentity: sourceIdentity,
                preservesFileIdentity: movePreservesFileIdentity(operation)
            )
        }

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let journalData = try encoder.encode(
            Journal(
                schemaVersion: schemaVersion,
                allowedRootPaths: context.allowedRootPaths,
                operations: journalOperations
            )
        )
        guard journalData.count <= maximumJournalByteCount else {
            throw FileMoveTransactionSecurityError.journalTooLarge
        }
        try journalData.write(to: context.journalURL, options: .atomic)

        let mover = moveItem ?? { sourceURL, destinationURL in
            try move(sourceURL, to: destinationURL, fileManager: fileManager)
        }
        var completedOperations: [JournalOperation] = []
        var pathsLeftInBothPlaces: [String] = []

        do {
            for journalOperation in journalOperations {
                let operation = journalOperation.operation
                guard journalOperation.sourceIdentity.matchesFile(
                    at: operation.sourceURL
                ) else {
                    throw FileMoveTransactionSecurityError.fileIdentityChanged
                }
                do {
                    try mover(operation.sourceURL, operation.destinationURL)
                } catch {
                    let paths = [operation.sourceURL, operation.destinationURL]
                    if paths.allSatisfy(fileSystemEntryExists(at:)) {
                        pathsLeftInBothPlaces = paths.map(\.path)
                    }
                    throw error
                }
                completedOperations.append(journalOperation)
                try verifyCompletedMove(journalOperation)
            }
        } catch {
            var rollbackErrors = rollback(
                completedOperations,
                moveItem: mover
            )
            if !pathsLeftInBothPlaces.isEmpty {
                rollbackErrors.append(
                    AppStrings.Errors.interruptedMoveCouldNotBeUndone(folderPaths: pathsLeftInBothPlaces)
                )
            }
            let cleanupErrors = removeJournalIfRollbackCompleted(
                at: context.journalURL,
                rollbackErrors: rollbackErrors,
                fileManager: fileManager
            )
            throw FileMoveTransactionError(
                primaryErrorDescription: error.localizedDescription,
                rollbackErrorDescriptions: rollbackErrors + cleanupErrors
            )
        }

        do {
            try fileManager.removeItem(at: context.journalURL)
        } catch {
            let rollbackErrors = rollback(
                completedOperations,
                moveItem: mover
            )
            let cleanupErrors = removeJournalIfRollbackCompleted(
                at: context.journalURL,
                rollbackErrors: rollbackErrors,
                fileManager: fileManager
            )
            throw FileMoveTransactionError(
                primaryErrorDescription: error.localizedDescription,
                rollbackErrorDescriptions: rollbackErrors + cleanupErrors
            )
        }
    }

    /// Whether an interrupted move still has to be undone.
    static func isUndoPending(context: FileMoveTransactionContext) -> Bool {
        fileSystemEntryExists(at: context.journalURL)
    }

    /// Call this before deleting an archived mod. The undo may need that folder,
    /// and it can be the only copy.
    static func requireNoPendingUndo(context: FileMoveTransactionContext) throws {
        guard !isUndoPending(context: context) else {
            throw InterruptedMoveError.undoPending
        }
    }

    /// The paths that undoing an interrupted move in another Mods folder needs.
    /// That can only be done once the folder is chosen again, and until then the
    /// archive can hold the only copy of its mods.
    static func pathsNeededByOtherFolders(
        than context: FileMoveTransactionContext,
        fileManager: FileManager = .default
    ) -> Set<String> {
        let journalURLs = (try? fileManager.contentsOfDirectory(
            at: context.journalDirectoryURL,
            includingPropertiesForKeys: nil
        )) ?? []
        // A journal that can't be read can't be undone either.
        let operations = journalURLs
            .filter { url in
                url.lastPathComponent.hasPrefix(FileMoveTransactionContext.journalNamePrefix)
                    && url.lastPathComponent != context.journalURL.lastPathComponent
            }
            .compactMap { try? loadJournal(at: $0) }
            .flatMap(\.operations)
            .map(\.operation)
        return Set(operations.flatMap { operation in
            [operation.sourceURL, operation.destinationURL]
                .map { canonicalPathResolvingExistingAncestor(for: $0) }
        })
    }

    /// Whether `url`, or something in it, is one of the needed paths. Then it must
    /// not be deleted.
    static func isNeeded(_ url: URL, by neededPaths: Set<String>) -> Bool {
        let path = canonicalPathResolvingExistingAncestor(for: url)
        return neededPaths.contains { $0 == path || $0.hasPrefix(path + "/") }
    }

    /// Undoes a move that a crash or restart interrupted.
    ///
    /// Throws `InterruptedMoveError` when folders are left as they were found.
    /// The journal stays only if trying again could help. Otherwise it is set
    /// aside, because it would block every later scan and move.
    static func recoverIfNeeded(
        context: FileMoveTransactionContext,
        fileManager: FileManager = .default,
        moveItem: ((URL, URL) throws -> Void)? = nil
    ) throws {
        guard isUndoPending(context: context) else {
            return
        }

        let journalOperations: [JournalOperation]
        do {
            journalOperations = try loadJournalOperations(
                context: context,
                fileManager: fileManager
            )
        } catch let error as FileMoveTransactionSecurityError {
            AppLog.scan.error("Refused the record of an interrupted move: \(error)")
            try setAsideJournal(context: context, fileManager: fileManager)
            throw InterruptedMoveError.unusableRecord
        }

        let mover = moveItem ?? { sourceURL, destinationURL in
            try move(sourceURL, to: destinationURL, fileManager: fileManager)
        }
        var remainingPaths: [String] = []
        var canRetry = false

        for journalOperation in journalOperations.reversed() {
            let operation = journalOperation.operation
            let sourceExists = fileSystemEntryExists(at: operation.sourceURL)
            let destinationExists = fileSystemEntryExists(at: operation.destinationURL)

            switch (sourceExists, destinationExists) {
            case (true, false):
                // The folder never moved, or it is already back.
                continue
            case (false, true):
                guard matchesMovedEndpoint(
                    journalOperation,
                    at: operation.destinationURL
                ) else {
                    remainingPaths.append(operation.destinationURL.path)
                    continue
                }
                do {
                    try mover(operation.destinationURL, operation.sourceURL)
                    guard matchesMovedEndpoint(
                        journalOperation,
                        at: operation.sourceURL
                    ),
                    !fileSystemEntryExists(at: operation.destinationURL)
                    else {
                        throw FileMoveTransactionSecurityError.fileIdentityChanged
                    }
                } catch {
                    AppLog.scan.error("Couldn't undo part of an interrupted move: \(error)")
                    remainingPaths.append(operation.destinationURL.path)
                    canRetry = true
                }
            case (true, true):
                // On one volume a move is a rename, so this folder never moved.
                // The other one is what it was going to replace.
                if journalOperation.preservesFileIdentity,
                   journalOperation.sourceIdentity.matchesFile(at: operation.sourceURL) {
                    continue
                }
                // Between two volumes a move is a copy and then a deletion, so
                // either folder can be the complete one.
                remainingPaths += [operation.sourceURL.path, operation.destinationURL.path]
            case (false, false):
                remainingPaths.append(operation.sourceURL.path)
            }
        }

        guard !remainingPaths.isEmpty else {
            try fileManager.removeItem(at: context.journalURL)
            return
        }
        if !canRetry {
            try setAsideJournal(context: context, fileManager: fileManager)
        }
        // Two moves can share a folder, as when an update replaces a mod.
        var seenPaths: Set<String> = []
        throw InterruptedMoveError.couldNotUndo(
            folderPaths: remainingPaths.filter { seenPaths.insert($0).inserted }
        )
    }

    /// Reads the journal and checks that every move in it stays inside the
    /// approved folders. Throws `FileMoveTransactionSecurityError` for a journal
    /// that must not be used.
    private static func loadJournal(at journalURL: URL) throws -> Journal {
        let values = try journalURL.resourceValues(
            forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        )
        guard values.isSymbolicLink != true else {
            throw FileMoveTransactionSecurityError.symbolicLinkEndpoint
        }
        guard values.isRegularFile == true else {
            throw FileMoveTransactionSecurityError.invalidJournal
        }
        guard values.fileSize ?? 0 <= maximumJournalByteCount else {
            throw FileMoveTransactionSecurityError.journalTooLarge
        }

        let data: Data
        do {
            data = try BoundedFileReader.readRegularFile(
                at: journalURL,
                maximumByteCount: maximumJournalByteCount
            )
        } catch BoundedFileReadError.exceedsLimit {
            throw FileMoveTransactionSecurityError.journalTooLarge
        } catch {
            throw FileMoveTransactionSecurityError.invalidJournal
        }
        let journal: Journal
        do {
            journal = try PropertyListDecoder().decode(Journal.self, from: data)
        } catch {
            throw FileMoveTransactionSecurityError.invalidJournal
        }
        guard journal.schemaVersion == schemaVersion else {
            throw FileMoveTransactionSecurityError.invalidJournal
        }
        return journal
    }

    private static func loadJournalOperations(
        context: FileMoveTransactionContext,
        fileManager: FileManager
    ) throws -> [JournalOperation] {
        let journal = try loadJournal(at: context.journalURL)
        guard journal.allowedRootPaths == context.allowedRootPaths else {
            throw FileMoveTransactionSecurityError.rootsDoNotMatch
        }
        guard !journal.operations.isEmpty else {
            throw FileMoveTransactionSecurityError.invalidJournal
        }

        let journalOperations = journal.operations.map {
            JournalOperation(
                operation: FileMoveOperation(
                    sourceURL: $0.operation.sourceURL.standardizedFileURL,
                    destinationURL: $0.operation.destinationURL.standardizedFileURL
                ),
                sourceIdentity: $0.sourceIdentity,
                preservesFileIdentity: $0.preservesFileIdentity
            )
        }
        try validateSecurityBoundary(
            journalOperations.map(\.operation),
            context: context,
            fileManager: fileManager
        )
        return journalOperations
    }

    private static func setAsideJournal(
        context: FileMoveTransactionContext,
        fileManager: FileManager
    ) throws {
        let recoveryURL = try RecoveredData.preserve(
            context.journalURL,
            fileManager: fileManager
        )
        AppLog.scan.error(
            "Kept the record of an interrupted move as \(recoveryURL.lastPathComponent, privacy: .public)"
        )
    }

    private static func prepareJournalDirectory(
        _ directoryURL: URL,
        fileManager: FileManager
    ) throws {
        if fileManager.fileExists(atPath: directoryURL.path) {
            let values = try directoryURL.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            guard values.isSymbolicLink != true else {
                throw FileMoveTransactionSecurityError.symbolicLinkEndpoint
            }
            guard values.isDirectory == true else {
                throw FileMoveTransactionSecurityError.invalidJournal
            }
        } else {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try fileManager.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: directoryURL.path
        )
    }

    private static func validateSecurityBoundary(
        _ operations: [FileMoveOperation],
        context: FileMoveTransactionContext,
        fileManager: FileManager
    ) throws {
        guard operations.count <= maximumOperationCount else {
            throw FileMoveTransactionSecurityError.tooManyOperations
        }

        for operation in operations {
            guard operation.sourceURL.isFileURL,
                  operation.destinationURL.isFileURL
            else {
                throw FileMoveTransactionSecurityError.operationOutsideApprovedFolders
            }

            let sourcePath = canonicalPathResolvingExistingAncestor(for: operation.sourceURL)
            let destinationPath = canonicalPathResolvingExistingAncestor(
                for: operation.destinationURL
            )
            guard sourcePath != destinationPath,
                  isStrictDescendant(sourcePath, ofAny: context.allowedRootPaths),
                  isStrictDescendant(destinationPath, ofAny: context.allowedRootPaths)
            else {
                throw FileMoveTransactionSecurityError.operationOutsideApprovedFolders
            }

            try validateExistingEndpoint(operation.sourceURL, fileManager: fileManager)
            try validateExistingEndpoint(operation.destinationURL, fileManager: fileManager)
        }
    }

    private static func validateExistingEndpoint(
        _ url: URL,
        fileManager: FileManager
    ) throws {
        guard fileManager.fileExists(atPath: url.path) else {
            return
        }

        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true else {
            throw FileMoveTransactionSecurityError.symbolicLinkEndpoint
        }
        guard values.isDirectory == true else {
            throw FileMoveTransactionSecurityError.nonDirectoryEndpoint
        }
    }

    private static func isStrictDescendant(_ path: String, ofAny roots: [String]) -> Bool {
        roots.contains { rootPath in
            path.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/")
        }
    }

    static func canonicalPathResolvingExistingAncestor(for url: URL) -> String {
        let standardizedURL = url.standardizedFileURL
        var unresolvedComponents: [String] = []
        var candidateURL = standardizedURL

        while !FileManager.default.fileExists(atPath: candidateURL.path) {
            let parentURL = candidateURL.deletingLastPathComponent()
            guard parentURL.path != candidateURL.path else {
                return standardizedURL.path
            }
            unresolvedComponents.append(candidateURL.lastPathComponent)
            candidateURL = parentURL
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(candidateURL.path, &pathBuffer) != nil else {
            return standardizedURL.path
        }

        let resolvedPath = String(
            decoding: pathBuffer
                .prefix { $0 != 0 }
                .map(UInt8.init(bitPattern:)),
            as: UTF8.self
        )
        return unresolvedComponents.reversed().reduce(resolvedPath) {
            URL(fileURLWithPath: $0, isDirectory: true)
                .appendingPathComponent($1)
                .path
        }
    }

    private static func preflight(
        _ operations: [FileMoveOperation],
        fileManager: FileManager
    ) throws {
        let sourcePaths = operations.map { $0.sourceURL.path }
        let destinationPaths = operations.map { $0.destinationURL.path }
        guard Set(sourcePaths).count == sourcePaths.count,
              Set(destinationPaths).count == destinationPaths.count
        else {
            throw CocoaError(.fileWriteFileExists)
        }

        let sourceIndices = Dictionary(
            uniqueKeysWithValues: sourcePaths.enumerated().map { ($0.element, $0.offset) }
        )

        for (index, operation) in operations.enumerated() {
            guard operation.sourceURL != operation.destinationURL else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            guard fileManager.fileExists(atPath: operation.sourceURL.path) else {
                throw CocoaError(
                    .fileNoSuchFile,
                    userInfo: [NSFilePathErrorKey: operation.sourceURL.path]
                )
            }

            let destinationExists = fileManager.fileExists(atPath: operation.destinationURL.path)
            if destinationExists {
                guard let sourceIndex = sourceIndices[operation.destinationURL.path],
                      sourceIndex < index
                else {
                    throw CocoaError(
                        .fileWriteFileExists,
                        userInfo: [NSFilePathErrorKey: operation.destinationURL.path]
                    )
                }
            }

            let destinationParentURL = operation.destinationURL.deletingLastPathComponent()
            guard fileManager.directoryExists(at: destinationParentURL) else {
                throw CocoaError(
                    .fileNoSuchFile,
                    userInfo: [NSFilePathErrorKey: destinationParentURL.path]
                )
            }
        }
    }

    /// On one disk a move is a rename. Between two disks it takes more.
    private static func move(
        _ sourceURL: URL,
        to destinationURL: URL,
        fileManager: FileManager
    ) throws {
        let operation = FileMoveOperation(sourceURL: sourceURL, destinationURL: destinationURL)
        if movePreservesFileIdentity(operation) {
            try fileManager.moveItem(at: sourceURL, to: destinationURL)
        } else {
            try fileManager.moveItemToAnotherDisk(at: sourceURL, to: destinationURL)
        }
    }

    private static func rollback(
        _ completedOperations: [JournalOperation],
        moveItem: (URL, URL) throws -> Void
    ) -> [String] {
        var errors: [String] = []
        for journalOperation in completedOperations.reversed() {
            let operation = journalOperation.operation
            do {
                guard !fileSystemEntryExists(at: operation.sourceURL),
                      matchesMovedEndpoint(
                          journalOperation,
                          at: operation.destinationURL
                      )
                else {
                    throw FileMoveTransactionSecurityError.fileIdentityChanged
                }
                try moveItem(operation.destinationURL, operation.sourceURL)
                guard matchesMovedEndpoint(
                    journalOperation,
                    at: operation.sourceURL
                ),
                !fileSystemEntryExists(at: operation.destinationURL)
                else {
                    throw FileMoveTransactionSecurityError.fileIdentityChanged
                }
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        return errors
    }

    private static func removeJournalIfRollbackCompleted(
        at journalURL: URL,
        rollbackErrors: [String],
        fileManager: FileManager
    ) -> [String] {
        guard rollbackErrors.isEmpty else {
            return []
        }

        do {
            try fileManager.removeItem(at: journalURL)
            return []
        } catch {
            return [error.localizedDescription]
        }
    }

    private static func verifyCompletedMove(
        _ journalOperation: JournalOperation
    ) throws {
        guard !fileSystemEntryExists(at: journalOperation.operation.sourceURL),
              matchesMovedEndpoint(
                  journalOperation,
                  at: journalOperation.operation.destinationURL
              )
        else {
            throw FileMoveTransactionSecurityError.fileIdentityChanged
        }
    }

    private static func matchesMovedEndpoint(
        _ journalOperation: JournalOperation,
        at url: URL
    ) -> Bool {
        if journalOperation.preservesFileIdentity {
            return journalOperation.sourceIdentity.matchesFile(at: url)
        }
        return journalOperation.sourceIdentity.matchesFileType(at: url)
    }

    private static func movePreservesFileIdentity(
        _ operation: FileMoveOperation
    ) -> Bool {
        let sourceVolume = try? operation.sourceURL.resourceValues(
            forKeys: [.volumeIdentifierKey]
        ).volumeIdentifier
        let destinationVolume = try? operation.destinationURL
            .deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeIdentifierKey])
            .volumeIdentifier
        guard let sourceVolume, let destinationVolume else {
            return false
        }
        return sourceVolume.isEqual(destinationVolume)
    }

    private static func fileSystemEntryExists(at url: URL) -> Bool {
        var metadata = stat()
        return lstat(url.path, &metadata) == 0
    }
}
