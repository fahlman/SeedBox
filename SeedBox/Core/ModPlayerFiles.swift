import Darwin
import Foundation

/// What is a player's own in a mod's folder, and what they would miss if a new
/// copy of the mod took the place of the old one: the settings file, and the
/// files that were put in the folder after the mod. The game writes some of
/// those, such as favorites or settings for one farm, and people add others.
///
/// macOS records when a file appeared in its folder. That tells added files from
/// the ones an old version came with, which must not end up in the new version.
/// Seed Box notes when it has copied a version, and what comes later was added.
/// A version that came another way arrives with its manifest, so what was there
/// earlier isn't taken for an added file: it can be left from a version before it.
enum ModPlayerFiles {
    struct CarryResult: Equatable {
        /// Whether the new copy got the old one's settings file.
        var carriedSettings = false
        /// Whether the new copy kept its own settings file, and the old one's is
        /// different.
        var leftSettings = false
        /// Whether something that is there couldn't be copied.
        var failed = false
    }

    private static let maximumSettingsByteCount = 64 * 1_024 * 1_024

    /// For a mod that Seed Box didn't copy. Its own files don't all arrive at the
    /// same moment, and copying a big mod takes a while, but each file soon follows
    /// the one before it.
    private static let longestPauseInArrival: TimeInterval = 60

    /// This attribute of the manifest holds the time at which Seed Box had copied
    /// all of the version's own files.
    private static let arrivalNoteName = "com.fahlsing.SeedBox.arrival-end"

    /// Added files that are carried over arrive together with the new version.
    /// This attribute tells the next update that they weren't part of it.
    private static let markName = "com.fahlsing.SeedBox.added-file"

    /// Notes that all of a version's own files are in its folder. Call it before
    /// anything else can add one. Without the note, what the game saves soon after
    /// the mod is added would pass for a part of the version.
    static func noteEndOfArrival(in modURL: URL) {
        let manifestPath = modURL.appendingPathComponent(ModManifestReader.fileName).path
        let note = Array(String(Date.now.timeIntervalSinceReferenceDate).utf8)
        if setxattr(manifestPath, arrivalNoteName, note, note.count, 0, XATTR_NOFOLLOW) != 0 {
            AppLog.scan.error("Couldn't note when \(modURL.lastPathComponent) arrived: error \(errno)")
        }
    }

    /// Copies the player's files from the mod at `oldURL` into the copy of it at
    /// `newURL`. An added file replaces nothing. The settings replace the ones the
    /// new copy came with, unless those can be the player's too.
    static func carry(
        from oldURL: URL,
        to newURL: URL,
        replacingSettings: Bool = true,
        fileManager: FileManager = .default
    ) -> CarryResult {
        var result = CarryResult()
        do {
            if replacingSettings || !hasSettings(at: newURL, fileManager: fileManager) {
                result.carriedSettings = try carrySettings(from: oldURL, to: newURL, fileManager: fileManager)
            } else if hasSettings(at: oldURL, fileManager: fileManager) {
                result.leftSettings = !fileManager.contentsEqual(
                    atPath: oldURL.appendingPathComponent(ModInfo.configFileName).path,
                    andPath: newURL.appendingPathComponent(ModInfo.configFileName).path
                )
            }
        } catch {
            result.failed = true
            AppLog.scan.error("Carrying config.json forward failed for \(oldURL.lastPathComponent): \(error)")
        }

        for path in addedPaths(in: oldURL, fileManager: fileManager) {
            do {
                try carryAddedFile(path, from: oldURL, to: newURL, fileManager: fileManager)
            } catch {
                result.failed = true
                AppLog.scan.error("Carrying an added file forward failed for \(oldURL.lastPathComponent): \(error)")
            }
        }
        return result
    }

    private static func hasSettings(at modURL: URL, fileManager: FileManager) -> Bool {
        fileManager.fileExists(
            atPath: modURL.appendingPathComponent(ModInfo.configFileName).path
        )
    }

    private static func carrySettings(
        from oldURL: URL,
        to newURL: URL,
        fileManager: FileManager
    ) throws -> Bool {
        guard hasSettings(at: oldURL, fileManager: fileManager) else {
            return false
        }

        let destinationURL = newURL.appendingPathComponent(ModInfo.configFileName)
        let stagedURL = newURL.appendingPathComponent(".seedbox-config-staging")
        try? fileManager.removeItem(at: stagedURL)
        do {
            let settings = try BoundedFileReader.readRegularFile(
                at: oldURL.appendingPathComponent(ModInfo.configFileName),
                maximumByteCount: maximumSettingsByteCount
            )
            try settings.write(to: stagedURL, options: .atomic)
            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: stagedURL)
            } else {
                try fileManager.moveItem(at: stagedURL, to: destinationURL)
            }
        } catch {
            try? fileManager.removeItem(at: stagedURL)
            throw error
        }
        return true
    }

    private static func carryAddedFile(
        _ path: String,
        from oldURL: URL,
        to newURL: URL,
        fileManager: FileManager
    ) throws {
        let destinationURL = newURL.appendingPathComponent(path)
        guard !fileManager.fileExists(atPath: destinationURL.path) else {
            return
        }

        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fileManager.copyItem(at: oldURL.appendingPathComponent(path), to: destinationURL)
        try fileManager.unlockItem(at: destinationURL)
        if setxattr(destinationURL.path, markName, nil, 0, 0, XATTR_NOFOLLOW) != 0 {
            AppLog.scan.error("An added file was carried forward, but the next update may leave it behind: error \(errno)")
        }
    }

    private struct ModFile {
        var path: String
        /// When the file appeared in the mod, or nil if the disk doesn't say.
        var arrivalDate: Date?
        /// Whether an update carried it over.
        var isMarked: Bool
    }

    /// The paths of the added files, from the mod's folder. The settings file
    /// isn't one of them, because it is always carried.
    private static func addedPaths(in modURL: URL, fileManager: FileManager) -> [String] {
        let files = listFiles(in: modURL, fileManager: fileManager)
            .filter { $0.path != ModInfo.configFileName }
        let manifestURL = modURL.appendingPathComponent(ModManifestReader.fileName)
        let lastArrivalDate = addedDate(of: manifestURL).map { manifestDate -> Date in
            // Copying a mod gives its files new dates, but keeps a note that was
            // made before.
            if let notedDate = notedEndOfArrival(manifestURL: manifestURL), notedDate >= manifestDate {
                return notedDate
            }
            return endOfArrival(startingAt: manifestDate, fileDates: files.compactMap(\.arrivalDate))
        }
        return files
            .filter { file in
                guard !file.isMarked else {
                    return true
                }
                guard let arrivalDate = file.arrivalDate, let lastArrivalDate else {
                    return false
                }
                return arrivalDate > lastArrivalDate
            }
            .map(\.path)
    }

    private static func notedEndOfArrival(manifestURL: URL) -> Date? {
        var note = [UInt8](repeating: 0, count: 64)
        let byteCount = getxattr(manifestURL.path, arrivalNoteName, &note, note.count, 0, XATTR_NOFOLLOW)
        guard byteCount > 0,
              let interval = TimeInterval(String(decoding: note.prefix(byteCount), as: UTF8.self))
        else {
            return nil
        }
        return Date(timeIntervalSinceReferenceDate: interval)
    }

    /// When the last file of the version that came at `startDate` arrived.
    private static func endOfArrival(startingAt startDate: Date, fileDates: [Date]) -> Date {
        var endDate = startDate
        for date in fileDates.sorted() where date > startDate {
            guard date.timeIntervalSince(endDate) <= longestPauseInArrival else {
                break
            }
            endDate = date
        }
        return endDate
    }

    /// The mod's files, without hidden ones and links.
    private static func listFiles(in modURL: URL, fileManager: FileManager) -> [ModFile] {
        guard let enumerator = fileManager.enumerator(atPath: modURL.path) else {
            return []
        }

        var files: [ModFile] = []
        var folderDates: [String: Date] = [:]
        while let path = enumerator.nextObject() as? String {
            let url = modURL.appendingPathComponent(path)
            guard !url.lastPathComponent.hasPrefix(".") else {
                enumerator.skipDescendants()
                continue
            }

            // Files in a folder that was moved here keep the dates they had in it.
            let parentPath = (path as NSString).deletingLastPathComponent
            let arrivalDate = [addedDate(of: url), folderDates[parentPath]].compactMap(\.self).max()
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true {
                folderDates[path] = arrivalDate
            } else if values?.isRegularFile == true {
                files.append(
                    ModFile(
                        path: path,
                        arrivalDate: arrivalDate,
                        isMarked: getxattr(url.path, markName, nil, 0, 0, XATTR_NOFOLLOW) >= 0
                    )
                )
            }
        }
        return files
    }

    private static func addedDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
    }
}
