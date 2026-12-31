import Darwin
import Foundation

/// What a chosen file or folder held when Seed Box read it. While it still matches,
/// the item holds nothing but what was read then.
struct SourceSnapshot: Equatable, Sendable {
    private let digest: String

    /// Nil when the item is missing, or when it is or holds something other than
    /// files and folders, which are never added.
    init?(url: URL, fileManager: FileManager = .default) {
        guard let root = Self.description(ofItemAtPath: url.path) else {
            return nil
        }

        var entries: [String] = []
        if fileManager.directoryExists(at: url) {
            guard let enumerator = fileManager.enumerator(atPath: url.path) else {
                return nil
            }
            for case let relativePath as String in enumerator {
                // Finder adds these on its own.
                guard (relativePath as NSString).lastPathComponent != ".DS_Store" else {
                    continue
                }
                let path = url.appendingPathComponent(relativePath).path
                guard let entry = Self.description(ofItemAtPath: path) else {
                    return nil
                }
                entries.append("\(relativePath)\n\(entry)")
            }
        }
        digest = StableDigest.sha256Hex(components: [root] + entries.sorted())
    }

    func matchesItem(at url: URL) -> Bool {
        SourceSnapshot(url: url) == self
    }

    /// Leaves out when a folder changed, because that also changes with things that
    /// don't count. What was added to it or removed shows in the list of items.
    private static func description(ofItemAtPath path: String) -> String? {
        var metadata = stat()
        guard lstat(path, &metadata) == 0 else {
            return nil
        }

        let created = "\(metadata.st_birthtimespec.tv_sec).\(metadata.st_birthtimespec.tv_nsec)"
        switch metadata.st_mode & UInt16(S_IFMT) {
        case UInt16(S_IFDIR):
            return "folder \(metadata.st_ino) \(created)"
        case UInt16(S_IFREG):
            let modified = "\(metadata.st_mtimespec.tv_sec).\(metadata.st_mtimespec.tv_nsec)"
            return "file \(metadata.st_ino) \(created) \(modified) \(metadata.st_size)"
        default:
            return nil
        }
    }
}

/// A chosen file or folder whose mods were all added, so it isn't needed any more.
struct SourceCleanupCandidate: Equatable, Sendable {
    var url: URL
    var snapshot: SourceSnapshot
}
