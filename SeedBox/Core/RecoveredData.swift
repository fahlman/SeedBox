import Foundation

/// Sets aside a data file Seed Box can't read, so it can start a new one
/// without deleting what the user had.
enum RecoveredData {
    static let folderName = "Recovered Data"

    /// Moves the file at `storeURL` into the `Recovered Data` folder beside it
    /// and returns its new location.
    static func preserve(
        _ storeURL: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        let recoveryDirectory = storeURL
            .deletingLastPathComponent()
            .appendingPathComponent(folderName, isDirectory: true)
        try fileManager.createDirectory(
            at: recoveryDirectory,
            withIntermediateDirectories: true
        )

        let storeName = storeURL.deletingPathExtension().lastPathComponent
        let recoveryURL = recoveryDirectory
            .appendingPathComponent("\(storeName) \(UUID().uuidString)")
            .appendingPathExtension(storeURL.pathExtension)
        try fileManager.moveItem(at: storeURL, to: recoveryURL)
        return recoveryURL
    }
}
