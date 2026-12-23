import XCTest
@testable import SeedBox

final class SeedBoxSetDocumentTests: SeedBoxTestCase {
    func testExportsRegularModSetWithEnrichedMetadata() throws {
        let mods = [
            makeMod(folder: "ContentPatcher", name: "Content Patcher", uniqueID: "Pathoschild.ContentPatcher", version: "2.0.0"),
            makeMod(folder: "Automate", name: "Automate", uniqueID: "Pathoschild.Automate", version: "1.2.3")
        ]

        let document = SeedBoxSetCodec.makeDocument(
            name: "My Set",
            disabledFolderNames: [".ContentPatcher", "Unknown Mod"],
            installedMods: mods
        )

        XCTAssertEqual(document.schemaVersion, SeedBoxSetDocument.currentSchemaVersion)
        XCTAssertEqual(document.kind, SeedBoxSetDocument.modSetKind)
        XCTAssertEqual(document.modSet.name, "My Set")
        // Folder names are canonicalized (dot stripped) and sorted.
        XCTAssertEqual(document.modSet.disabledMods.map(\.folderName), ["ContentPatcher", "Unknown Mod"])

        let cp = try XCTUnwrap(document.modSet.disabledMods.first { $0.folderName == "ContentPatcher" })
        XCTAssertEqual(cp.modName, "Content Patcher")
        XCTAssertEqual(cp.uniqueID, "Pathoschild.ContentPatcher")
        XCTAssertEqual(cp.version, "2.0.0")

        // A folder with no matching installed mod still exports, without metadata.
        let unknown = try XCTUnwrap(document.modSet.disabledMods.first { $0.folderName == "Unknown Mod" })
        XCTAssertNil(unknown.modName)
        XCTAssertNil(unknown.uniqueID)
    }

    func testRoundTripsThroughEncodeAndDecode() throws {
        let mods = [makeMod(folder: "ContentPatcher", name: "Content Patcher", uniqueID: "Pathoschild.ContentPatcher", version: "2.0.0")]
        let document = SeedBoxSetCodec.makeDocument(
            name: "Favorites",
            disabledFolderNames: ["ContentPatcher"],
            installedMods: mods
        )

        let data = try SeedBoxSetCodec.encode(document)
        let decoded = try SeedBoxSetCodec.decode(data)

        XCTAssertEqual(decoded, document)

        // And it maps back to a usable Mod Set with a fresh id.
        let set = SeedBoxSetCodec.modSet(from: decoded, id: "imported")
        XCTAssertEqual(set.id, "imported")
        XCTAssertEqual(set.name, "Favorites")
        XCTAssertEqual(set.disabledFolderNames, ["ContentPatcher"])
    }

    func testNamesCanHoldAnyEmojiOrLanguage() throws {
        // The farmer is a man and a sheaf of rice with an invisible joiner between
        // them, and the Persian word has an invisible break in the middle.
        for name in ["\u{1F468}\u{200D}\u{1F33E} Farm", "می\u{200C}خواهم", "🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"] {
            let document = SeedBoxSetCodec.makeDocument(
                name: name,
                disabledFolderNames: [name],
                installedMods: [makeMod(folder: name, name: name, uniqueID: name, version: "1.0.0")]
            )

            let decoded = try SeedBoxSetCodec.decode(SeedBoxSetCodec.encode(document))

            XCTAssertEqual(decoded.modSet.name, name)
            XCTAssertEqual(decoded.modSet.disabledMods.map(\.folderName), [name])
            XCTAssertEqual(decoded.modSet.disabledMods.map(\.modName), [name])
        }
    }

    func testNamesCannotHoldControlCharactersOrChangeTheOrderOfText() {
        for name in ["Bell\u{7}", "Line\nbreak", "\u{202E}tesdoobdees", "\u{2066}Isolated"] {
            let document = SeedBoxSetCodec.makeDocument(
                name: name,
                disabledFolderNames: [],
                installedMods: []
            )

            XCTAssertThrowsError(try SeedBoxSetCodec.encode(document), name) { error in
                XCTAssertEqual(error as? SeedBoxSetError, .invalidContents)
            }
        }
    }

    func testExportLeavesOutAManifestDetailItCannotUse() throws {
        let document = SeedBoxSetCodec.makeDocument(
            name: "Favorites",
            disabledFolderNames: ["ContentPatcher"],
            installedMods: [
                makeMod(
                    folder: "ContentPatcher",
                    name: "Content\nPatcher",
                    uniqueID: "Pathoschild.ContentPatcher",
                    version: "2.0.0"
                )
            ]
        )

        let mod = try XCTUnwrap(
            SeedBoxSetCodec.decode(SeedBoxSetCodec.encode(document)).modSet.disabledMods.first
        )
        XCTAssertEqual(mod.folderName, "ContentPatcher")
        XCTAssertNil(mod.modName)
        XCTAssertEqual(mod.uniqueID, "Pathoschild.ContentPatcher")
    }

    func testExportContainsNoPrivatePathsOrSensitiveData() throws {
        let mods = [makeMod(
            folder: "ContentPatcher",
            name: "Content Patcher",
            uniqueID: "Pathoschild.ContentPatcher",
            version: "2.0.0",
            url: URL(fileURLWithPath: "/Users/someone/Library/Application Support/Stardew/Mods/ContentPatcher")
        )]

        let data = try SeedBoxSetCodec.encode(
            SeedBoxSetCodec.makeDocument(name: "Set", disabledFolderNames: ["ContentPatcher"], installedMods: mods)
        )
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))

        XCTAssertFalse(json.contains("/Users/"))
        XCTAssertFalse(json.lowercased().contains("bookmark"))
        XCTAssertFalse(json.contains("Application Support"))
    }

    func testDecodeRejectsMalformedData() throws {
        let data = Data("{ not json".utf8)
        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .malformedData)
        }
    }

    func testDecodeRejectsOversizedDocumentBeforeParsing() {
        let data = Data(
            repeating: 0x20,
            count: SeedBoxSetDocument.maximumDocumentByteCount + 1
        )

        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .tooLarge)
        }
    }

    func testDecodeRejectsPathLikeFolderName() {
        let data = Data(
            #"""
            {
              "schemaVersion": 1,
              "kind": "modSet",
              "generator": "Seed Box",
              "modSet": {
                "name": "Unsafe",
                "disabledMods": [
                  {"folderName": "../../Elsewhere"}
                ]
              }
            }
            """#.utf8
        )

        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .invalidContents)
        }
    }

    func testEncodeRejectsExcessiveModCount() {
        let mod = SeedBoxSetDocument.ExportedMod(
            folderName: "Mod",
            modName: nil,
            uniqueID: nil,
            version: nil
        )
        let document = SeedBoxSetDocument(
            schemaVersion: SeedBoxSetDocument.currentSchemaVersion,
            kind: SeedBoxSetDocument.modSetKind,
            generator: SeedBoxSetDocument.generatorName,
            modSet: SeedBoxSetDocument.ExportedModSet(
                name: "Too Many",
                disabledMods: Array(
                    repeating: mod,
                    count: SeedBoxSetDocument.maximumDisabledModCount + 1
                )
            )
        )

        XCTAssertThrowsError(try SeedBoxSetCodec.encode(document)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .tooManyMods)
        }
    }

    func testDecodeRejectsUnsupportedKind() throws {
        let data = Data(#"{"schemaVersion":1,"kind":"smartSet","generator":"Seed Box","modSet":{"name":"x","disabledMods":[]}}"#.utf8)
        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .unsupportedKind("smartSet"))
        }
    }

    func testDecodeRejectsFutureVersion() throws {
        let future = SeedBoxSetDocument.currentSchemaVersion + 1
        let data = Data(#"{"schemaVersion":\#(future),"kind":"modSet","generator":"Seed Box","modSet":{"name":"x","disabledMods":[]}}"#.utf8)
        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .futureVersion(future))
        }
    }

    func testDecodeRejectsUnsupportedOldVersion() throws {
        let data = Data(#"{"schemaVersion":0,"kind":"modSet","generator":"Seed Box","modSet":{"name":"x","disabledMods":[]}}"#.utf8)
        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .unsupportedVersion(0))
        }
    }

    func testDecodeRejectsMissingName() throws {
        let data = Data(#"{"schemaVersion":1,"kind":"modSet","generator":"Seed Box","modSet":{"name":"   ","disabledMods":[]}}"#.utf8)
        XCTAssertThrowsError(try SeedBoxSetCodec.decode(data)) { error in
            XCTAssertEqual(error as? SeedBoxSetError, .missingName)
        }
    }

    func testDecodeIgnoresUnknownForwardCompatibleFields() throws {
        // A same-version file with extra fields decodes (fields ignored).
        let data = Data(#"{"schemaVersion":1,"kind":"modSet","generator":"Seed Box","futureField":true,"modSet":{"name":"x","disabledMods":[],"extra":42}}"#.utf8)
        let decoded = try SeedBoxSetCodec.decode(data)
        XCTAssertEqual(decoded.modSet.name, "x")
    }

    func testImportedModSetAvoidsNameCollisions() throws {
        let existing = [
            ModSet(id: "a", name: "Favorites", disabledFolderNames: []),
            ModSet(id: "b", name: "Favorites 2", disabledFolderNames: [])
        ]
        let document = SeedBoxSetCodec.makeDocument(
            name: "Favorites",
            disabledFolderNames: ["ContentPatcher"],
            installedMods: []
        )

        let imported = SeedBoxSetCodec.importedModSet(from: document, existingSets: existing)
        XCTAssertEqual(imported.name, "Favorites 3")
        XCTAssertEqual(imported.disabledFolderNames, ["ContentPatcher"])
        XCTAssertFalse(existing.contains { $0.id == imported.id })
    }

    func testImportedModSetKeepsUniqueNameUnchanged() throws {
        let existing = [ModSet(id: "a", name: "Favorites", disabledFolderNames: [])]
        let document = SeedBoxSetCodec.makeDocument(
            name: "Stardew Valley Expanded",
            disabledFolderNames: [],
            installedMods: []
        )

        let imported = SeedBoxSetCodec.importedModSet(from: document, existingSets: existing)
        XCTAssertEqual(imported.name, "Stardew Valley Expanded")
    }

    private func makeMod(
        folder: String,
        name: String,
        uniqueID: String,
        version: String,
        url: URL? = nil
    ) -> ModInfo {
        ModInfo(
            folderName: folder,
            url: url ?? URL(fileURLWithPath: "/tmp/\(folder)"),
            isEnabled: true,
            manifest: ModManifest(
                name: name,
                author: "Author",
                version: version,
                description: nil,
                uniqueID: uniqueID,
                entryDll: nil,
                minimumApiVersion: nil,
                updateKeys: nil,
                contentPackFor: nil,
                dependencies: nil
            )
        )
    }
}
