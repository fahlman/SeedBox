import Foundation
import OSLog

enum AuditLogAction: String, Codable, Equatable, Sendable {
    case modsFolderSelected
    case modsFolderCreated
    case modsAdded
    case modsInstallSkipped
    case modsUpdated
    case modEnabled
    case modDisabled
    case modDeleted
    case modRestored
    case modMovedToTrash
    case sourceFilesMovedToTrash
    case modSetCreated
    case modSetImported
    case modSetRenamed
    case modSetBaseChanged
    case modSetApplied
    case modSetDeleted
    case archivesPruned
    case modUpdatesChecked
    case duplicatesResolved
    case problemSearch
    case logFolderSelected
}

enum AuditLogSubjectKind: String, Codable, Equatable, Sendable {
    case mod
    case modSet
    case modsFolder
    case sourceFile
    case archive
}

struct AuditLogSubject: Codable, Equatable, Sendable {
    var kind: AuditLogSubjectKind
    var id: String?
    var name: String
    var path: String?
}

struct AuditLogEntry: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var timestamp: Date
    var action: AuditLogAction
    var summary: String
    var modsDirectoryPath: String
    var selectedModSetID: String
    var selectedModSetName: String?
    var appliedModSetID: String?
    var subjects: [AuditLogSubject]
    var details: [String: String]

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        action: AuditLogAction,
        summary: String,
        modsDirectoryPath: String,
        selectedModSetID: String,
        selectedModSetName: String?,
        appliedModSetID: String?,
        subjects: [AuditLogSubject] = [],
        details: [String: String] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.action = action
        self.summary = summary
        self.modsDirectoryPath = modsDirectoryPath
        self.selectedModSetID = selectedModSetID
        self.selectedModSetName = selectedModSetName
        self.appliedModSetID = appliedModSetID
        self.subjects = subjects
        self.details = details
    }
}

struct AuditTrailState: Equatable, Sendable {
    var logPath: String
    /// Every readable entry in the log, oldest first.
    var entries: [AuditLogEntry]
    var lastErrorMessage: String?

    /// The entries that Activity shows.
    var recentEntries: [AuditLogEntry] {
        Array(entries.suffix(AuditLogStore.recentEntryLimit))
    }
}

enum AuditLogStore {
    static let recentEntryLimit = 100
    static let storedEntryLimit = 1_000

    private struct StoredAuditLog: Codable {
        var entries: [StoredEntry] = []

        var readableEntries: [AuditLogEntry] {
            entries.compactMap { storedEntry in
                guard case .readable(let entry) = storedEntry else {
                    return nil
                }
                return entry
            }
        }
    }

    /// An entry this version can't read, such as one with an action that a newer
    /// version added, stays in the file unchanged and doesn't affect the rest.
    private enum StoredEntry: Codable {
        case readable(AuditLogEntry)
        case unreadable(PropertyListValue)

        init(from decoder: Decoder) throws {
            do {
                self = .readable(try AuditLogEntry(from: decoder))
            } catch is DecodingError {
                self = .unreadable(try PropertyListValue(from: decoder))
            }
        }

        func encode(to encoder: Encoder) throws {
            switch self {
            case .readable(let entry):
                try entry.encode(to: encoder)
            case .unreadable(let value):
                try value.encode(to: encoder)
            }
        }
    }

    private static let logger = Logger(
        subsystem: "com.fahlsing.SeedBox",
        category: "Audit"
    )

    /// Returns every readable entry, including the new one.
    @discardableResult
    static func append(
        _ entry: AuditLogEntry,
        to logURL: URL,
        fileManager: FileManager = .default,
        retentionLimit: Int = storedEntryLimit
    ) throws -> [AuditLogEntry] {
        let directoryURL = logURL.deletingLastPathComponent()
        if !fileManager.directoryExists(at: directoryURL) {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
        }

        var persistedEntry = entry
        // XML property lists store dates to whole-second precision. Keep the
        // in-memory tail identical to what a later launch will decode.
        persistedEntry.timestamp = Date(
            timeIntervalSince1970: floor(entry.timestamp.timeIntervalSince1970)
        )

        var storedLog: StoredAuditLog
        do {
            storedLog = try loadStoredLog(from: logURL)
        } catch is DecodingError {
            // Without this, a damaged file would block every later entry.
            let recoveryURL = try RecoveredData.preserve(logURL, fileManager: fileManager)
            logger.error(
                "Kept an unreadable activity log as \(recoveryURL.lastPathComponent, privacy: .public)"
            )
            storedLog = StoredAuditLog()
        }
        storedLog.entries.append(.readable(persistedEntry))
        let normalizedRetentionLimit = max(retentionLimit, recentEntryLimit)
        if storedLog.entries.count > normalizedRetentionLimit {
            storedLog.entries = Array(storedLog.entries.suffix(normalizedRetentionLimit))
        }
        try save(storedLog, to: logURL)
        logger.info(
            "\(persistedEntry.action.rawValue, privacy: .public): \(consoleSummary(for: persistedEntry), privacy: .private)"
        )
        return storedLog.readableEntries
    }

    static func loadEntries(from logURL: URL) throws -> [AuditLogEntry] {
        try loadStoredLog(from: logURL).readableEntries
    }

    private static func loadStoredLog(from logURL: URL) throws -> StoredAuditLog {
        guard FileManager.default.fileExists(atPath: logURL.path) else {
            return StoredAuditLog()
        }

        let data = try Data(contentsOf: logURL)
        guard !data.isEmpty else {
            return StoredAuditLog()
        }

        return try PropertyListDecoder().decode(StoredAuditLog.self, from: data)
    }

    private static func save(_ storedLog: StoredAuditLog, to logURL: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let data = try encoder.encode(storedLog)
        try data.write(to: logURL, options: .atomic)
    }

    private static func consoleSummary(for entry: AuditLogEntry) -> String {
        switch entry.action {
        case .modsFolderSelected:
            return AppStrings.Audit.selectedModsFolder
        case .modsFolderCreated:
            return AppStrings.Audit.createdModsFolder
        default:
            return summaryByRedactingPaths(from: entry)
        }
    }

    private static func summaryByRedactingPaths(from entry: AuditLogEntry) -> String {
        var summary = entry.summary
        let pathFragments = ([entry.modsDirectoryPath] + entry.subjects.compactMap(\.path))
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }

        for path in pathFragments {
            summary = summary.replacingOccurrences(of: path, with: "[path]")
        }

        return summary
    }
}
