import Foundation

/// File-level export and import of Mod Sets as `.seedboxset` documents,
/// independent of any UI. The view layer supplies the destination/source URL
/// (from a save/open panel); this type owns turning a Mod Set into bytes and
/// untrusted bytes back into a Mod Set.
enum ModSetTransfer {
    /// Builds the export document for a set, resolving inheritance so an
    /// inheriting set travels as a self-contained regular set.
    static func exportDocument(
        for set: ModSet,
        mods: [ModInfo],
        in allSets: [ModSet]
    ) -> SeedBoxSetDocument {
        SeedBoxSetCodec.makeDocument(
            name: set.name,
            disabledFolderNames: ModSetResolver.resolvedDisabledFolderNames(for: set, in: allSets),
            installedMods: mods
        )
    }

    /// Encodes the export document for a set to `.seedboxset` bytes.
    static func exportData(
        for set: ModSet,
        mods: [ModInfo],
        in allSets: [ModSet]
    ) throws -> Data {
        try SeedBoxSetCodec.encode(exportDocument(for: set, mods: mods, in: allSets))
    }

    /// Reads and validates a `.seedboxset` file.
    static func readDocument(fromFileAt url: URL) throws -> SeedBoxSetDocument {
        let data: Data
        do {
            data = try BoundedFileReader.readRegularFile(
                at: url,
                maximumByteCount: SeedBoxSetDocument.maximumDocumentByteCount
            )
        } catch BoundedFileReadError.exceedsLimit {
            throw SeedBoxSetError.tooLarge
        } catch {
            throw SeedBoxSetError.malformedData
        }

        return try SeedBoxSetCodec.decode(data)
    }
}
