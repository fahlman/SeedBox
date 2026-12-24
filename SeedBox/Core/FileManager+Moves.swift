import Darwin
import Foundation

extension FileManager {
    /// Moves an item to another disk, which means copying it and then deleting
    /// the original. A locked file would stop the deletion halfway, so the locks
    /// come off the original first. The copy keeps them.
    ///
    /// If this throws, the original is complete and the copy is gone, except when
    /// putting back what was already deleted fails too. Then both stay, and the
    /// copy is the complete one.
    func moveItemToAnotherDisk(at sourceURL: URL, to destinationURL: URL) throws {
        guard fileType(at: destinationURL) == nil else {
            throw CocoaError(
                .fileWriteFileExists,
                userInfo: [NSFilePathErrorKey: destinationURL.path]
            )
        }

        do {
            try copyItem(at: sourceURL, to: destinationURL)
            try unlockItem(at: sourceURL)
        } catch {
            try? unlockItem(at: destinationURL)
            try? removeItem(at: destinationURL)
            throw error
        }

        do {
            try removeItem(at: sourceURL)
        } catch {
            do {
                try putBackMissingItems(from: destinationURL, to: sourceURL)
                try unlockItem(at: destinationURL)
                try removeItem(at: destinationURL)
            } catch let undoError {
                AppLog.scan.error("Couldn't undo a move between disks: \(undoError)")
            }
            throw error
        }
    }

    private func putBackMissingItems(from copyURL: URL, to originalURL: URL) throws {
        guard let originalType = fileType(at: originalURL) else {
            try copyItem(at: copyURL, to: originalURL)
            return
        }
        guard originalType == S_IFDIR, fileType(at: copyURL) == S_IFDIR else {
            return
        }
        for childURL in try contentsOfDirectory(at: copyURL, includingPropertiesForKeys: nil) {
            try putBackMissingItems(
                from: childURL,
                to: originalURL.appendingPathComponent(childURL.lastPathComponent)
            )
        }
    }

    /// What is at the place itself, without following a link, or nil if nothing is.
    private func fileType(at url: URL) -> mode_t? {
        var information = stat()
        guard lstat(url.path, &information) == 0 else {
            return nil
        }
        return information.st_mode & S_IFMT
    }
}
