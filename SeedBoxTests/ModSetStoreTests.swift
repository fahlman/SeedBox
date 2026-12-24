import XCTest
@testable import SeedBox

final class ModSetStoreTests: SeedBoxTestCase {
    func testCreatesAndPersistsStarterSets() throws {
        let install = try makeInstall()
        let consoleCommandsURL = install.modDirectoryURL.appendingPathComponent("ConsoleCommands")
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let saveBackupURL = install.modDirectoryURL.appendingPathComponent(".SaveBackup")

        try FileManager.default.createDirectory(at: consoleCommandsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: saveBackupURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Console Commands",
            to: consoleCommandsURL,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try writeManifest(name: "Content Patcher", to: contentPatcherURL)
        try writeManifest(
            name: "Save Backup",
            to: saveBackupURL,
            uniqueID: "SMAPI.SaveBackup"
        )

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)

        XCTAssertEqual(sets.map(\.name), [
            ModSetStore.allSetName,
            ModSetStore.defaultSetName,
            ModSetStore.noneSetName
        ])

        let allSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.allSetID })
        XCTAssertFalse(allSet.isUserEditable)
        XCTAssertFalse(allSet.isUserEditable)
        XCTAssertFalse(allSet.isUserDeletable)
        XCTAssertEqual(allSet.disabledFolderNames, [])

        let defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertFalse(defaultSet.isUserEditable)
        XCTAssertFalse(defaultSet.isUserEditable)
        XCTAssertFalse(defaultSet.isUserDeletable)
        XCTAssertEqual(defaultSet.name, ModSetStore.defaultSetName)
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])

        let noneSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertFalse(noneSet.isUserEditable)
        XCTAssertFalse(noneSet.isUserEditable)
        XCTAssertFalse(noneSet.isUserDeletable)
        XCTAssertEqual(noneSet.disabledFolderNames, ["ConsoleCommands", "ContentPatcher", "SaveBackup"])

        let expectedEditabilityBySetID = [
            ModSetStore.allSetID: false,
            ModSetStore.defaultSetID: false,
            ModSetStore.noneSetID: false
        ]
        for (setID, isEditable) in expectedEditabilityBySetID {
            let payload = try storedModSetPayload(id: setID, install: install)
            XCTAssertEqual(payload["isEditable"] as? Bool, isEditable)
        }
    }

    func testListingSavedSetsWritesNothing() throws {
        let install = try makeInstall()
        XCTAssertEqual(
            Set(ModSetStore.savedSetSummaries(install: install).map(\.id)),
            [ModSetStore.allSetID, ModSetStore.defaultSetID, ModSetStore.noneSetID]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: install.modSetDirectoryURL.path))

        try makeInstalledMod(name: "Automate", in: install)
        let mods = try ModLibrary.scan(install: install)
        _ = try ModSetStore.loadSets(install: install, currentMods: mods)
        try ModSetStore.saveSet(
            ModSet(id: "winter", name: "Winter", disabledFolderNames: ["Automate"]),
            install: install
        )
        let unreadableURL = install.modSetDirectoryURL.appendingPathComponent("damaged.plist")
        try Data("not a property list".utf8).write(to: unreadableURL)
        let filesBefore = try setFileContents(in: install)

        // The mods folder can be missing, as on a drive that isn't connected.
        try FileManager.default.removeItem(at: install.modDirectoryURL)
        let listedSets = ModSetStore.savedSetSummaries(install: install)
        XCTAssertEqual(try setFileContents(in: install), filesBefore)

        let loadedSets = try ModSetStore.loadSetsWithIssues(install: install, currentMods: mods).sets
        XCTAssertEqual(loadedSets.count, 4)
        XCTAssertEqual(listedSets, loadedSets.map(ModSetSummary.init(modSet:)))
    }

    func testDefaultStarterSetUsesSMAPIBundledModsOnly() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            folderName: "ConsoleCommands",
            enabled: false,
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            folderName: "SaveBackup",
            enabled: false,
            uniqueID: "SMAPI.SaveBackup"
        )
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)

        let defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])
    }

    func testDefaultStarterSetUsesKnownSMAPIFolderNamesWithoutUniqueIDs() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            folderName: "ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            folderName: "SaveBackup"
        )
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)

        let defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])
    }

    /// The Default and None sets are saved again whenever the mods change. When
    /// that fails, as on a full disk, they must not disappear.
    func testASetThatCannotBeSavedStaysInTheList() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Automate", in: install)
        let setIDs = try ModSetStore.loadSets(
            install: install,
            currentMods: ModLibrary.scan(install: install)
        ).map(\.id)
        try makeInstalledMod(name: "Chests", in: install)
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o500)
        defer {
            try? setPermissions(0o755)
        }

        let result = try ModSetStore.loadSetsWithIssues(
            install: install,
            currentMods: ModLibrary.scan(install: install)
        )

        XCTAssertEqual(result.sets.map(\.id), setIDs)
        let defaultSet = try XCTUnwrap(result.sets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertEqual(defaultSet.disabledFolderNames, ["Automate", "Chests"])
        XCTAssertEqual(result.issues.count, 2)
    }

    /// All, Default, and None are made on the first start. That can fail for some
    /// of them, or for all.
    func testMissingAppProvidedSetsAreListedAndMadeLater() throws {
        let install = try makeInstall()
        try writeStoredModSet(name: "My Saved Mods", disabledFolderNames: [], isEditable: true, install: install)
        let setIDs = [ModSetStore.allSetID, ModSetStore.defaultSetID, "saved-set", ModSetStore.noneSetID]
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modSetDirectoryURL.path
            )
        }
        try setPermissions(0o500)
        defer {
            try? setPermissions(0o755)
        }

        let result = try ModSetStore.loadSetsWithIssues(install: install, currentMods: [])
        XCTAssertEqual(result.sets.map(\.id), setIDs)
        XCTAssertEqual(result.issues.map(\.fileName), ["all.plist", "default.plist", "none.plist"])

        try setPermissions(0o755)
        XCTAssertEqual(try ModSetStore.loadSets(install: install, currentMods: []).map(\.id), setIDs)
        XCTAssertNoThrow(try storedModSetPayload(id: ModSetStore.defaultSetID, install: install))
    }

    func testLoadsStoredUserSetWithoutChangingNameOrContents() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            folderName: "ConsoleCommands",
            uniqueID: "SMAPI.ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            folderName: "SaveBackup",
            uniqueID: "SMAPI.SaveBackup"
        )
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )
        try writeStoredModSet(
            id: "saved-set",
            name: "My Saved Mods",
            disabledFolderNames: ["SaveBackup"],
            install: install
        )

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)

        let savedSet = try XCTUnwrap(sets.first { $0.id == "saved-set" })
        XCTAssertEqual(savedSet.name, "My Saved Mods")
        XCTAssertTrue(savedSet.isUserEditable)
        XCTAssertEqual(savedSet.disabledFolderNames, ["SaveBackup"])
        let payload = try storedModSetPayload(id: "saved-set", install: install)
        XCTAssertEqual(payload["isEditable"] as? Bool, true)
    }

    func testRefreshesAppProvidedSetContentsWhenModsChange() throws {
        let install = try makeInstall()
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let saveBackupURL = install.modDirectoryURL.appendingPathComponent("SaveBackup")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: contentPatcherURL)

        var mods = try ModLibrary.scan(install: install)
        var sets = try ModSetStore.loadSets(install: install, currentMods: mods)
        var allSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.allSetID })
        var defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        var noneSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertEqual(allSet.disabledFolderNames, [])
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])
        XCTAssertEqual(noneSet.disabledFolderNames, ["ContentPatcher"])

        try FileManager.default.createDirectory(at: saveBackupURL, withIntermediateDirectories: true)
        try writeManifest(name: "Save Backup", to: saveBackupURL)

        mods = try ModLibrary.scan(install: install)
        sets = try ModSetStore.loadSets(install: install, currentMods: mods)
        allSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.allSetID })
        defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        noneSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.noneSetID })
        XCTAssertEqual(allSet.disabledFolderNames, [])
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])
        XCTAssertEqual(noneSet.disabledFolderNames, ["ContentPatcher", "SaveBackup"])
    }

    func testSavesAndLoadsUserSet() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let mods = try ModLibrary.scan(install: install)
        let loadedSets = try ModSetStore.loadSets(install: install, currentMods: mods)
        let sourceSet = ModSetStore.snapshotSet(
            id: "current",
            name: AppStrings.ModSetNames.current,
            from: mods
        )
        let userSet = try ModSetStore.createSet(
            named: "Stardew Valley Expanded",
            from: sourceSet,
            existingSets: loadedSets
        )

        try ModSetStore.saveSet(userSet, install: install)

        let reloadedSets = try ModSetStore.loadSets(install: install, currentMods: mods)
        let savedSet = try XCTUnwrap(reloadedSets.first(where: { $0.id == userSet.id }))
        XCTAssertEqual(savedSet.name, "Stardew Valley Expanded")
        XCTAssertTrue(savedSet.isUserEditable)
        let payload = try storedModSetPayload(id: savedSet.id, install: install)
        XCTAssertEqual(payload["isEditable"] as? Bool, true)
    }

    func testMigratesStoredAppProvidedSetWithoutEditabilityFlag() throws {
        let install = try makeInstall()
        try writeStoredModSet(
            id: ModSetStore.allSetID,
            name: ModSetStore.allSetName,
            disabledFolderNames: [],
            install: install
        )

        let sets = try ModSetStore.loadSets(install: install, currentMods: [])

        let allSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.allSetID })
        XCTAssertFalse(allSet.isUserEditable)
        XCTAssertFalse(allSet.isUserEditable)
        XCTAssertFalse(allSet.isUserDeletable)

        let payload = try storedModSetPayload(id: ModSetStore.allSetID, install: install)
        XCTAssertEqual(payload["isEditable"] as? Bool, false)
    }

    func testCorrectsStoredDefaultSetToIncludeSMAPIBundledMods() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Console Commands",
            in: install,
            folderName: "ConsoleCommands"
        )
        try makeInstalledMod(
            name: "Save Backup",
            in: install,
            folderName: "SaveBackup"
        )
        try makeInstalledMod(
            name: "Content Patcher",
            in: install,
            folderName: "ContentPatcher"
        )
        try writeStoredModSet(
            id: ModSetStore.defaultSetID,
            name: ModSetStore.defaultSetName,
            disabledFolderNames: ["ConsoleCommands", "ContentPatcher", "SaveBackup"],
            isEditable: true,
            install: install
        )

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)

        let defaultSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.defaultSetID })
        XCTAssertFalse(defaultSet.isUserEditable)
        XCTAssertEqual(defaultSet.disabledFolderNames, ["ContentPatcher"])

        let payload = try storedModSetPayload(id: ModSetStore.defaultSetID, install: install)
        XCTAssertEqual(payload["isEditable"] as? Bool, false)
        XCTAssertEqual(payload["disabledFolderNames"] as? [String], ["ContentPatcher"])
    }

    func testAnIncludedSetWithoutAFileIsMadeAgain() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let mods = try ModLibrary.scan(install: install)
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)
        let allSet = try XCTUnwrap(sets.first { $0.id == ModSetStore.allSetID })

        try ModSetStore.deleteSet(allSet, install: install)

        let reloadedSets = try ModSetStore.loadSets(install: install, currentMods: mods)
        XCTAssertEqual(reloadedSets, sets)
    }

    func testRejectsDuplicateSetNamesCaseInsensitive() throws {
        let baseSet = ModSet(
            id: "base",
            name: "Base",
            disabledFolderNames: []
        )
        let existing = [
            baseSet,
            ModSet(
                id: UUID().uuidString,
                name: "Stardew Valley Expanded",
                disabledFolderNames: []
            )
        ]

        XCTAssertThrowsError(
            try ModSetStore.createSet(
                named: "stardew valley expanded",
                from: baseSet,
                existingSets: existing
            )
        ) { error in
            XCTAssertEqual(error as? ModSetStoreError, .duplicateSetName("stardew valley expanded"))
        }
    }

    func testRejectsUserSetNamedDefault() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)

        let mods = try ModLibrary.scan(install: install)
        let loadedSets = try ModSetStore.loadSets(install: install, currentMods: mods)
        let defaultSet = try XCTUnwrap(loadedSets.first { $0.id == ModSetStore.defaultSetID })

        XCTAssertThrowsError(
            try ModSetStore.createSet(
                named: "default",
                from: defaultSet,
                existingSets: loadedSets
            )
        ) { error in
            XCTAssertEqual(error as? ModSetStoreError, .duplicateSetName("default"))
        }
    }

    func testApplySetTogglesModsFromDisabledFolderList() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let enabledURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let disabledURL = install.modDirectoryURL.appendingPathComponent(".SaveBackup")

        try FileManager.default.createDirectory(at: enabledURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: enabledURL)
        try writeManifest(name: "Save Backup", to: disabledURL)

        let setToApply = ModSet(
            id: "test-set",
            name: "Test Set",
            disabledFolderNames: ["ContentPatcher"]
        )

        _ = try ModSetStore.applySet(setToApply, install: install)

        let modsAfterApply = try ModLibrary.scan(install: install)
        let statusByFolder = Dictionary(
            uniqueKeysWithValues: modsAfterApply.map { ($0.enabledFolderName, $0.isEnabled) }
        )
        XCTAssertEqual(statusByFolder["ContentPatcher"], false)
        XCTAssertEqual(statusByFolder["SaveBackup"], true)
    }

    func testApplySetLeavesTheSecondCopyOfAModOff() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, version: "2.0.0")
        try makeInstalledMod(name: "Alpha", in: install, enabled: false, version: "1.0.0")
        try makeInstalledMod(name: "Bravo", in: install)
        let set = ModSet(id: "favorites", name: "Favorites", disabledFolderNames: ["Bravo"])

        XCTAssertEqual(try ModSetStore.applySet(set, in: [set], install: install), 1)

        let mods = try ModLibrary.scan(install: install)
        XCTAssertEqual(Set(mods.map(\.folderName)), ["Alpha", ".Alpha", ".Bravo"])
        XCTAssertTrue(ModSetResolver.matches(set, mods: mods, in: [set]))
    }

    func testApplySetThatTurnsOffAModWithTwoCopiesSaysSo() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Alpha", in: install, enabled: false)
        try makeInstalledMod(name: "Bravo", in: install)
        let set = ModSet(id: "none", name: "Nothing", disabledFolderNames: ["Alpha", "Bravo"])

        XCTAssertThrowsError(try ModSetStore.applySet(set, in: [set], install: install)) { error in
            guard case .hasEnabledAndDisabledCopies("Alpha") = error as? ModLibraryError else {
                return XCTFail("Expected hasEnabledAndDisabledCopies error, got \(error).")
            }
        }

        let mods = try ModLibrary.scan(install: install)
        XCTAssertEqual(Set(mods.map(\.folderName)), ["Alpha", ".Alpha", "Bravo"])
        // The game loads the copy that is on, so a set without Alpha isn't in effect.
        let withoutAlpha = ModSet(id: "without-alpha", name: "Without Alpha", disabledFolderNames: ["Alpha"])
        XCTAssertFalse(ModSetResolver.matches(withoutAlpha, mods: mods, in: [withoutAlpha]))
        XCTAssertEqual(
            ModSetStore.snapshotSet(id: "now", name: "Now", from: mods).disabledFolderNames,
            []
        )
    }

    func testRejectsUnsafeSetIDWithoutWritingOutsideStore() throws {
        let install = try makeInstall()
        let escapedURL = install.modSetDirectoryURL
            .deletingLastPathComponent()
            .appendingPathComponent("escaped.plist")
        let set = ModSet(
            id: "../escaped",
            name: "Unsafe",
            disabledFolderNames: []
        )

        XCTAssertThrowsError(try ModSetStore.saveSet(set, install: install)) { error in
            XCTAssertEqual(error as? ModSetStoreError, .invalidSetID("../escaped"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: escapedURL.path))
    }

    func testReportsStoredIDMismatchWithoutDiscardingValidSets() throws {
        let install = try makeInstall()
        try writeStoredModSet(
            id: "valid-set",
            name: "Valid",
            disabledFolderNames: [],
            install: install
        )

        let mismatchedPayload: [String: Any] = [
            "id": "../escaped",
            "name": "Unsafe",
            "disabledFolderNames": []
        ]
        let mismatchedData = try PropertyListSerialization.data(
            fromPropertyList: mismatchedPayload,
            format: .xml,
            options: 0
        )
        let mismatchedURL = install.modSetDirectoryURL
            .appendingPathComponent("mismatched.plist")
        try mismatchedData.write(to: mismatchedURL, options: .atomic)

        let result = try ModSetStore.loadSetsWithIssues(
            install: install,
            currentMods: []
        )

        XCTAssertEqual(
            result.sets.map(\.id),
            [ModSetStore.allSetID, ModSetStore.defaultSetID, ModSetStore.noneSetID, "valid-set"]
        )
        XCTAssertEqual(result.issues.map(\.fileName), ["mismatched.plist"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: mismatchedURL.path))
        XCTAssertThrowsError(
            try ModSetStore.loadSets(install: install, currentMods: [])
        )
    }

    private func writeStoredModSet(
        id: String = "saved-set",
        name: String,
        disabledFolderNames: [String],
        isEditable: Bool? = nil,
        install: StardewInstall
    ) throws {
        try FileManager.default.createDirectory(
            at: install.modSetDirectoryURL,
            withIntermediateDirectories: true
        )
        var payload: [String: Any] = [
            "id": id,
            "name": name,
            "disabledFolderNames": disabledFolderNames
        ]
        if let isEditable {
            payload["isEditable"] = isEditable
        }
        let data = try PropertyListSerialization.data(
            fromPropertyList: payload,
            format: .xml,
            options: 0
        )
        try data.write(
            to: install.modSetDirectoryURL.appendingPathComponent("\(id).plist"),
            options: .atomic
        )
    }

    private func setFileContents(in install: StardewInstall) throws -> [String: Data] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: install.modSetDirectoryURL,
            includingPropertiesForKeys: nil
        )
        return try Dictionary(
            uniqueKeysWithValues: urls.map { ($0.lastPathComponent, try Data(contentsOf: $0)) }
        )
    }

    private func storedModSetPayload(id: String, install: StardewInstall) throws -> [String: Any] {
        let url = install.modSetDirectoryURL.appendingPathComponent("\(id).plist")
        let data = try Data(contentsOf: url)
        let payload = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return try XCTUnwrap(payload)
    }
}
