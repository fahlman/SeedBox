import Darwin
import Foundation

/// Tells whether a path still leads to the same file or folder.
///
/// It leaves out the device number, which can change when the Mac restarts or
/// the drive is connected again. The number isn't needed: another item with the
/// same inode would also have to have been created at the same instant.
struct SourceFileIdentity: Codable, Equatable, Sendable {
    private var inode: UInt64
    private var fileType: UInt16
    private var birthSeconds: Int64
    private var birthNanoseconds: Int64

    init?(url: URL) {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            return nil
        }

        let fileType = metadata.st_mode & UInt16(S_IFMT)
        guard fileType == UInt16(S_IFREG) || fileType == UInt16(S_IFDIR) else {
            return nil
        }

        inode = metadata.st_ino
        self.fileType = fileType
        birthSeconds = Int64(metadata.st_birthtimespec.tv_sec)
        birthNanoseconds = Int64(metadata.st_birthtimespec.tv_nsec)
    }

    func matchesFile(at url: URL) -> Bool {
        SourceFileIdentity(url: url) == self
    }

    func matchesFileType(at url: URL) -> Bool {
        SourceFileIdentity(url: url)?.fileType == fileType
    }
}

struct SourceCleanupCandidate: Equatable, Sendable {
    var url: URL
    var identity: SourceFileIdentity
}
