import Foundation
import UniformTypeIdentifiers

/// Errors raised when reading an untrusted `.seedboxset` file.
enum SeedBoxSetError: Error, Equatable, LocalizedError, Sendable {
    /// The payload is too large to be a reasonable Mod Set document.
    case tooLarge
    /// The data is not valid JSON or is missing required structure.
    case malformedData
    /// The document is not a Mod Set document.
    case unsupportedKind(String)
    /// The schema version is older than this build can read.
    case unsupportedVersion(Int)
    /// The schema version is newer than this build understands.
    case futureVersion(Int)
    /// The Mod Set has no usable name.
    case missingName
    /// The document contains more mod references than Seed Box will process.
    case tooManyMods
    /// A name or identifier is not safe to use as Mod Set metadata.
    case invalidContents

    var errorDescription: String? {
        switch self {
        case .tooLarge:
            return AppStrings.SeedBoxSet.tooLarge
        case .malformedData:
            return AppStrings.SeedBoxSet.malformedData
        case .unsupportedKind:
            return AppStrings.SeedBoxSet.unsupportedKind
        case .unsupportedVersion:
            return AppStrings.SeedBoxSet.unsupportedVersion
        case .futureVersion:
            return AppStrings.SeedBoxSet.futureVersion
        case .missingName:
            return AppStrings.SeedBoxSet.missingName
        case .tooManyMods:
            return AppStrings.SeedBoxSet.tooManyMods
        case .invalidContents:
            return AppStrings.SeedBoxSet.invalidContents
        }
    }
}

/// A portable, versioned representation of a Mod Set for backup, sharing, and
/// transfer between Macs.
///
/// The format deliberately carries only what a receiving Mac needs to recreate
/// a Mod Set and explain missing mods: a name and, for each mod the set
/// disables, its folder name plus identifying manifest metadata. It never
/// includes mod contents, archived mods, configs, logs, diagnostics,
/// security-scoped bookmarks, or absolute local paths.
struct SeedBoxSetDocument: Codable, Equatable, Sendable {
    /// The schema version this build writes.
    static let currentSchemaVersion = 1
    /// The oldest schema version this build can still read.
    static let minimumSupportedSchemaVersion = 1
    static let fileExtension = "seedboxset"
    /// Reverse-DNS identifier for the document type, used when the file type is
    /// registered with the system later (see #105).
    static let contentTypeIdentifier = "com.fahlsing.seedbox.modset"
    static let modSetKind = "modSet"
    static let generatorName = "Seed Box"
    static let maximumDocumentByteCount = 4 * 1_024 * 1_024
    static let maximumDisabledModCount = 10_000

    fileprivate static let maximumSetNameByteCount = 512
    fileprivate static let maximumFolderNameByteCount = 255
    fileprivate static let maximumMetadataByteCount = 2_048

    /// The registered content type, used by file panels and document opening.
    /// Falls back to JSON before the exported type is registered.
    static var contentType: UTType {
        UTType(contentTypeIdentifier) ?? .json
    }

    var schemaVersion: Int
    var kind: String
    var generator: String
    var modSet: ExportedModSet

    struct ExportedModSet: Codable, Equatable, Sendable {
        var name: String
        var disabledMods: [ExportedMod]
    }

    /// A mod referenced by the set. Folder name identifies it for matching;
    /// the manifest fields let a receiving Mac explain a missing mod without
    /// needing the mod itself.
    struct ExportedMod: Codable, Equatable, Sendable {
        var folderName: String
        var modName: String?
        var uniqueID: String?
        var version: String?
    }
}

enum SeedBoxSetCodec {
    /// Builds an export document for a Mod Set defined by `disabledFolderNames`,
    /// enriching each entry with metadata from the installed mods where known.
    ///
    /// `disabledFolderNames` should be the set's fully resolved disabled list,
    /// so an inheriting set exports as a self-contained regular set.
    static func makeDocument(
        name: String,
        disabledFolderNames: [String],
        installedMods: [ModInfo]
    ) -> SeedBoxSetDocument {
        let modsByToken = Dictionary(
            installedMods.map { ($0.enabledFolderName.normalizedFolderToken, $0) },
            uniquingKeysWith: { existing, _ in existing }
        )

        var seenTokens: Set<String> = []
        var disabledMods: [SeedBoxSetDocument.ExportedMod] = []
        for folderName in disabledFolderNames {
            let canonicalName = folderName.trimmingPrefix(Character("."))
            let token = canonicalName.normalizedFolderToken
            guard !token.isEmpty, !seenTokens.contains(token) else {
                continue
            }
            seenTokens.insert(token)

            let manifest = modsByToken[token]?.manifest
            disabledMods.append(
                SeedBoxSetDocument.ExportedMod(
                    folderName: canonicalName,
                    modName: usableMetadata(manifest?.name),
                    uniqueID: usableMetadata(manifest?.uniqueID),
                    version: usableMetadata(manifest?.version)
                )
            )
        }

        disabledMods.sort {
            $0.folderName.localizedCaseInsensitiveCompare($1.folderName) == .orderedAscending
        }

        return SeedBoxSetDocument(
            schemaVersion: SeedBoxSetDocument.currentSchemaVersion,
            kind: SeedBoxSetDocument.modSetKind,
            generator: SeedBoxSetDocument.generatorName,
            modSet: SeedBoxSetDocument.ExportedModSet(name: name, disabledMods: disabledMods)
        )
    }

    /// A detail from a mod's manifest, or nil if the format doesn't allow it. The
    /// folder name is what matters, so one odd detail doesn't stop an export.
    private static func usableMetadata(_ text: String?) -> String? {
        guard let text = text?.trimmedNonEmpty, optionalMetadataIsSafe(text) else {
            return nil
        }
        return text
    }

    static func encode(_ document: SeedBoxSetDocument) throws -> Data {
        try validateContents(of: document)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(document)
        guard data.count <= SeedBoxSetDocument.maximumDocumentByteCount else {
            throw SeedBoxSetError.tooLarge
        }
        return data
    }

    /// Decodes and validates an untrusted `.seedboxset` payload.
    ///
    /// The version and kind are checked from a minimal envelope first, so a
    /// future-version file is reported clearly even if its full structure has
    /// changed.
    static func decode(_ data: Data) throws -> SeedBoxSetDocument {
        guard data.count <= SeedBoxSetDocument.maximumDocumentByteCount else {
            throw SeedBoxSetError.tooLarge
        }

        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw SeedBoxSetError.malformedData
        }

        guard envelope.kind == SeedBoxSetDocument.modSetKind else {
            throw SeedBoxSetError.unsupportedKind(envelope.kind)
        }
        if envelope.schemaVersion > SeedBoxSetDocument.currentSchemaVersion {
            throw SeedBoxSetError.futureVersion(envelope.schemaVersion)
        }
        if envelope.schemaVersion < SeedBoxSetDocument.minimumSupportedSchemaVersion {
            throw SeedBoxSetError.unsupportedVersion(envelope.schemaVersion)
        }

        let document: SeedBoxSetDocument
        do {
            document = try JSONDecoder().decode(SeedBoxSetDocument.self, from: data)
        } catch {
            throw SeedBoxSetError.malformedData
        }

        try validateContents(of: document)

        return document
    }

    /// Converts a validated document into a local Mod Set definition. A fresh
    /// id is assigned so the import never collides with or overwrites an
    /// existing set by id.
    static func modSet(
        from document: SeedBoxSetDocument,
        id: String = UUID().uuidString
    ) -> ModSet {
        ModSet(
            id: id,
            name: document.modSet.name,
            disabledFolderNames: document.modSet.disabledMods.map(\.folderName)
        )
    }

    /// Builds a Mod Set ready to add to `existingSets`, giving it a fresh id and
    /// a name that does not collide with an existing set (appending a number
    /// when needed) so importing never overwrites or duplicates a set.
    static func importedModSet(
        from document: SeedBoxSetDocument,
        existingSets: [ModSet],
        id: String = UUID().uuidString
    ) -> ModSet {
        let baseName = document.modSet.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ModSet(
            id: id,
            name: uniqueName(baseName, among: existingSets),
            disabledFolderNames: document.modSet.disabledMods.map(\.folderName)
        )
    }

    private static func uniqueName(_ base: String, among existingSets: [ModSet]) -> String {
        let takenNames = Set(
            existingSets.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        guard takenNames.contains(base.lowercased()) else {
            return base
        }

        var suffix = 2
        while takenNames.contains("\(base) \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    private static func validateContents(
        of document: SeedBoxSetDocument
    ) throws {
        let name = document.modSet.name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !name.isEmpty else {
            throw SeedBoxSetError.missingName
        }
        guard isSafeMetadataText(
            name,
            maximumByteCount: SeedBoxSetDocument.maximumSetNameByteCount
        ) else {
            throw SeedBoxSetError.invalidContents
        }
        guard document.modSet.disabledMods.count
                <= SeedBoxSetDocument.maximumDisabledModCount
        else {
            throw SeedBoxSetError.tooManyMods
        }

        for mod in document.modSet.disabledMods {
            guard isSafeFolderName(mod.folderName),
                  optionalMetadataIsSafe(mod.modName),
                  optionalMetadataIsSafe(mod.uniqueID),
                  optionalMetadataIsSafe(mod.version)
            else {
                throw SeedBoxSetError.invalidContents
            }
        }
    }

    private static func isSafeFolderName(_ folderName: String) -> Bool {
        guard let trimmedName = folderName.trimmedNonEmpty,
              trimmedName.utf8.count
                <= SeedBoxSetDocument.maximumFolderNameByteCount,
              !trimmedName.contains("/"),
              !trimmedName.contains("\\"),
              !trimmedName.utf8.contains(0)
        else {
            return false
        }

        let canonicalName = trimmedName.trimmingPrefix(Character("."))
        return !canonicalName.isEmpty
            && canonicalName != "."
            && canonicalName != ".."
            && isSafeMetadataText(
                canonicalName,
                maximumByteCount: SeedBoxSetDocument.maximumFolderNameByteCount
            )
    }

    private static func optionalMetadataIsSafe(_ text: String?) -> Bool {
        guard let text else {
            return true
        }
        return isSafeMetadataText(
            text,
            maximumByteCount: SeedBoxSetDocument.maximumMetadataByteCount
        )
    }

    private static func isSafeMetadataText(
        _ text: String,
        maximumByteCount: Int
    ) -> Bool {
        guard text.utf8.count <= maximumByteCount else {
            return false
        }
        return !text.unicodeScalars.contains(where: isUnsafe)
    }

    /// Control characters, and the ones that show text in another order than it
    /// is stored. Other invisible characters are part of ordinary words and emoji.
    private static func isUnsafe(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x202A...0x202E, 0x2066...0x2069:
            true
        default:
            scalar.properties.generalCategory == .control
        }
    }

    /// Minimal header used to validate version and kind before a full decode.
    private struct Envelope: Decodable {
        var schemaVersion: Int
        var kind: String
    }
}
