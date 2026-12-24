import Darwin
import Foundation

extension FileManager {
    /// Takes the lock off a file or folder, and off everything in it, and lets
    /// its owner change it. Neither moving nor deleting works before that, and
    /// deleting would stop halfway. What a link points at stays as it is.
    func unlockItem(at url: URL) throws {
        var information = stat()
        guard lstat(url.path, &information) == 0 else {
            throw Self.lastError(at: url)
        }

        let lock = UInt32(UF_IMMUTABLE | UF_APPEND)
        if information.st_flags & lock != 0,
           lchflags(url.path, information.st_flags & ~lock) != 0 {
            throw Self.lastError(at: url)
        }

        let type = information.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG else {
            return
        }
        let ownerAccess = type == S_IFDIR ? S_IRWXU : S_IRUSR | S_IWUSR
        if information.st_mode & ownerAccess != ownerAccess,
           chmod(url.path, information.st_mode & ~S_IFMT | ownerAccess) != 0 {
            throw Self.lastError(at: url)
        }

        guard type == S_IFDIR else {
            return
        }
        for childURL in try contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            try unlockItem(at: childURL)
        }
    }

    /// Whether someone locked the item or anything in it, such as with Finder's
    /// Get Info window.
    func isLocked(at url: URL) -> Bool {
        var information = stat()
        guard lstat(url.path, &information) == 0 else {
            return false
        }
        guard information.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) == 0 else {
            return true
        }
        guard information.st_mode & S_IFMT == S_IFDIR else {
            return false
        }
        let childURLs = (try? contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return childURLs.contains(where: isLocked)
    }

    private static func lastError(at url: URL) -> NSError {
        NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(errno),
            userInfo: [NSFilePathErrorKey: url.path]
        )
    }
}
