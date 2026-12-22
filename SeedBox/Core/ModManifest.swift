import Foundation

struct ModManifest: Codable, Equatable, Sendable {
    struct ContentPackFor: Codable, Equatable, Sendable {
        var uniqueID: String?
        var minimumVersion: String?

        fileprivate enum CodingKeys: String, CodingKey, CaseIterable {
            case uniqueID = "UniqueID"
            case minimumVersion = "MinimumVersion"
        }
    }

    struct Dependency: Codable, Equatable, Sendable {
        var uniqueID: String?
        var isRequired: Bool?
        var minimumVersion: String?

        fileprivate enum CodingKeys: String, CodingKey, CaseIterable {
            case uniqueID = "UniqueID"
            case isRequired = "IsRequired"
            case minimumVersion = "MinimumVersion"
        }
    }

    var name: String?
    var author: String?
    var version: String?
    var description: String?
    var uniqueID: String?
    var entryDll: String?
    var minimumApiVersion: String?
    var updateKeys: [String]?
    var contentPackFor: ContentPackFor?
    var dependencies: [Dependency]?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name = "Name"
        case author = "Author"
        case version = "Version"
        case description = "Description"
        case uniqueID = "UniqueID"
        case entryDll = "EntryDll"
        case minimumApiVersion = "MinimumApiVersion"
        case updateKeys = "UpdateKeys"
        case contentPackFor = "ContentPackFor"
        case dependencies = "Dependencies"
    }

    /// Decodes a manifest whatever the letter case of its field names. SMAPI
    /// ignores the case too, so a mod with "UniqueId" works in the game.
    static func decode(from data: Data) throws -> ModManifest {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { path in
            let key = path[path.count - 1]
            return fieldKeys[key.stringValue.lowercased()] ?? key
        }
        return try decoder.decode(ModManifest.self, from: data)
    }

    private static let fieldKeys: [String: any CodingKey] = {
        var keys: [any CodingKey] = CodingKeys.allCases
        keys += ContentPackFor.CodingKeys.allCases as [any CodingKey]
        keys += Dependency.CodingKeys.allCases as [any CodingKey]
        return Dictionary(
            keys.map { ($0.stringValue.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }()
}

extension ModManifest {
    /// The mod's name, or nil if it is blank. What has the manifest falls back
    /// to its folder's name.
    var displayName: String? {
        name?.trimmedNonEmpty
    }

    /// The ID in the form that mods are compared by, or nil if it is blank.
    var normalizedUniqueID: String? {
        uniqueID?.trimmedNonEmpty?.normalizedDependencyID
    }

    var isContentPatcherPack: Bool {
        contentPackFor?.uniqueID?.trimmedNonEmpty?.normalizedDependencyID
            == "Pathoschild.ContentPatcher".normalizedDependencyID
    }

    var typeText: String {
        isContentPatcherPack ? AppStrings.Mods.contentPatcher : AppStrings.Mods.smapi
    }
}
