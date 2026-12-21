import Foundation

/// Where Seed Box moves the original download after adding a mod from it.
protocol SourceFileTrashing: Sendable {
    /// Returns the item's new location when the system reports one.
    func moveToTrash(_ url: URL) throws -> URL?
}

struct SystemSourceFileTrash: SourceFileTrashing {
    func moveToTrash(_ url: URL) throws -> URL? {
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }
}
