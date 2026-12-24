import XCTest
@testable import SeedBox

final class ModLibraryTests: SeedBoxTestCase {
    func testModIdentityIsStableWithoutExposingItsFolderPath() {
        let enabledURL = URL(
            fileURLWithPath: "/Users/someone/Library/Stardew/Mods/ContentPatcher"
        )
        let disabledURL = enabledURL
            .deletingLastPathComponent()
            .appendingPathComponent(".ContentPatcher")

        let enabledID = ModInfo.stableID(
            folderName: "ContentPatcher",
            url: enabledURL
        )
        let disabledID = ModInfo.stableID(
            folderName: ".ContentPatcher",
            url: disabledURL
        )
        let otherInstallID = ModInfo.stableID(
            folderName: "ContentPatcher",
            url: URL(fileURLWithPath: "/Volumes/External/Mods/ContentPatcher")
        )

        XCTAssertEqual(enabledID, disabledID)
        XCTAssertNotEqual(enabledID, otherInstallID)
        XCTAssertTrue(enabledID.hasPrefix("mod-"))
        XCTAssertFalse(enabledID.contains("/Users/"))
        XCTAssertFalse(enabledID.contains("Library"))
        XCTAssertFalse(enabledID.contains("ContentPatcher"))
    }

    func testScansEnabledAndDisabledMods() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let enabledURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let disabledURL = install.modDirectoryURL.appendingPathComponent(".SaveBackup")

        try FileManager.default.createDirectory(at: enabledURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: enabledURL)
        try writeManifest(name: "Save Backup", to: disabledURL)

        let mods = try ModLibrary.scan(install: install)

        XCTAssertEqual(mods.map(\.displayName), ["Content Patcher", "Save Backup"])
        XCTAssertEqual(mods.map(\.isEnabled), [true, false])
    }

    func testDecodesContentPackAndDependencies() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("ExamplePack")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Example Pack",
            to: modURL,
            contentPackForUniqueID: "Pathoschild.ContentPatcher",
            dependencies: [
                ("AnotherMod.UniqueID", true),
                ("Optional.Mod", false)
            ]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "ExamplePack" })
        )
        let manifest = try XCTUnwrap(mod.manifest)

        XCTAssertEqual(manifest.contentPackFor?.uniqueID, "Pathoschild.ContentPatcher")
        XCTAssertEqual(manifest.dependencies?.count, 2)
        XCTAssertEqual(manifest.dependencies?.first?.uniqueID, "AnotherMod.UniqueID")
        XCTAssertEqual(manifest.dependencies?.first?.isRequired, true)
        XCTAssertEqual(mod.typeText, "Content Patcher")
        XCTAssertEqual(mod.manifestMetadataText, "For Pathoschild.ContentPatcher • 1 required + 1 optional dep")
    }

    func testDisplaysUpdateSourcesFromManifestUpdateKeys() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("FarmTypeManager")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Farm Type Manager",
            to: modURL,
            updateKeys: ["Nexus:3231", "GitHub:Esca-MMC/FarmTypeManager", "ModDrop:598755"]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "FarmTypeManager" })
        )

        XCTAssertEqual(mod.manifest?.updateKeys, ["Nexus:3231", "GitHub:Esca-MMC/FarmTypeManager", "ModDrop:598755"])
        XCTAssertEqual(mod.updateSourceText, "Nexus, GitHub, ModDrop")
    }

    func testClassifiesManifestModsAsSMAPI() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("SaveBackup")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Save Backup", to: modURL)

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "SaveBackup" })
        )

        XCTAssertEqual(mod.typeText, "SMAPI")
    }

    func testTreatsDependenciesWithoutIsRequiredAsRequired() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackWithDefaultRequiredDependency")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack With Default Required Dependency",
            to: modURL,
            uniqueID: "Author.PackWithDefaultRequiredDependency",
            dependencies: [
                ("Framework.RequiredByDefault", nil),
                ("Framework.Optional", false)
            ]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first {
                $0.folderName == "PackWithDefaultRequiredDependency"
            }
        )

        XCTAssertEqual(mod.manifestMetadataText, "1 required + 1 optional dep")
        XCTAssertEqual(mod.missingRequiredDependencyIDs, ["Framework.RequiredByDefault"])
        XCTAssertEqual(mod.missingOptionalDependencyIDs, ["Framework.Optional"])
    }

    func testFlagsMissingRequiredDependencies() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackA")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack A",
            to: modURL,
            uniqueID: "Author.PackA",
            dependencies: [
                ("Framework.Required", true),
                ("Framework.Optional", false)
            ]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "PackA" })
        )

        XCTAssertEqual(mod.missingRequiredDependencyIDs, ["Framework.Required"])
        XCTAssertEqual(mod.missingRequiredDependenciesText, "Missing required: Framework.Required is not installed")
        XCTAssertEqual(mod.missingOptionalDependencyIDs, ["Framework.Optional"])
        XCTAssertEqual(mod.missingOptionalDependenciesText, "Missing optional: Framework.Optional is not installed")
    }

    func testPreflightWarnsWhenEnablingModWithMissingRequiredDependency() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent(".PackA")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack A",
            to: modURL,
            uniqueID: "Author.PackA",
            dependencies: [
                ("Framework.Required", true)
            ]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == ".PackA" })
        )

        XCTAssertEqual(
            ModDependencyPreflight.missingRequiredDependencyIDsIfEnabled(
                mod,
                among: try ModLibrary.scan(install: install)
            ),
            ["Framework.Required"]
        )
    }

    func testPreflightWarnsWhenDisablingEnabledRequiredDependency() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackA")
        let dependencyURL = install.modDirectoryURL.appendingPathComponent("FrameworkRequired")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dependencyURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack A",
            to: modURL,
            uniqueID: "Author.PackA",
            dependencies: [
                ("Framework.Required", true)
            ]
        )
        try writeManifest(
            name: "Framework Required",
            to: dependencyURL,
            uniqueID: "Framework.Required"
        )

        let mods = try ModLibrary.scan(install: install)
        let dependency = try XCTUnwrap(
            mods.first(where: { $0.displayName == "Framework Required" })
        )

        XCTAssertEqual(
            ModDependencyPreflight.enabledDependentsIfDisabled(
                dependency,
                among: mods
            )
            .map(\.displayName),
            ["Pack A"]
        )
    }

    func testPreflightWarnsWhenDisablingContentPackHost() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let expandedURL = install.modDirectoryURL.appendingPathComponent("StardewValleyExpanded")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: expandedURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: contentPatcherURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Stardew Valley Expanded",
            to: expandedURL,
            uniqueID: "FlashShifter.StardewValleyExpandedCP",
            contentPackForUniqueID: "Pathoschild.ContentPatcher"
        )

        let mods = try ModLibrary.scan(install: install)
        let contentPatcher = try XCTUnwrap(
            mods.first(where: { $0.displayName == "Content Patcher" })
        )

        XCTAssertEqual(
            ModDependencyPreflight.enabledDependentsIfDisabled(
                contentPatcher,
                among: mods
            )
            .map(\.displayName),
            ["Stardew Valley Expanded"]
        )
    }

    func testPreflightWarnsWhenApplyingSetWouldDisableRequiredDependency() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackA")
        let dependencyURL = install.modDirectoryURL.appendingPathComponent("FrameworkRequired")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dependencyURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack A",
            to: modURL,
            uniqueID: "Author.PackA",
            dependencies: [
                ("Framework.Required", true)
            ]
        )
        try writeManifest(
            name: "Framework Required",
            to: dependencyURL,
            uniqueID: "Framework.Required"
        )

        let issues = ModDependencyPreflight.issues(
            applying: ModSet(
                id: "broken",
                name: "Broken",
                disabledFolderNames: ["FrameworkRequired"],
            ),
            to: try ModLibrary.scan(install: install)
        )

        XCTAssertEqual(issues.map(\.modName), ["Pack A"])
        XCTAssertEqual(issues.first?.missingRequiredDependencyIDs, ["Framework.Required"])
        XCTAssertEqual(issues.first?.unsatisfiedRequirements.map(\.problem), [.disabled])
        XCTAssertEqual(issues.first?.dependencySummaryText, "Framework Required is disabled")
    }

    func testFlagsMissingOptionalDependencies() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackOptional")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack Optional",
            to: modURL,
            uniqueID: "Author.PackOptional",
            dependencies: [("Framework.OptionalOnly", false)]
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "PackOptional" })
        )

        XCTAssertFalse(mod.hasMissingRequiredDependencies)
        XCTAssertEqual(mod.missingOptionalDependencyIDs, ["Framework.OptionalOnly"])
    }

    func testTreatsDisabledRequiredDependencyAsMissing() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackB")
        let disabledDependencyURL = install.modDirectoryURL.appendingPathComponent(".FrameworkRequired")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledDependencyURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack B",
            to: modURL,
            uniqueID: "Author.PackB",
            dependencies: [("Framework.Required", true)]
        )
        try writeManifest(
            name: "Framework Required",
            to: disabledDependencyURL,
            uniqueID: "Framework.Required"
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "PackB" })
        )

        XCTAssertEqual(mod.missingRequiredDependencyIDs, ["Framework.Required"])
        XCTAssertEqual(mod.missingRequiredDependencies.first?.problem, .disabled)
        XCTAssertEqual(mod.missingRequiredDependenciesText, "Missing required: Framework Required is disabled")
    }

    func testFlagsDisabledContentPackHostAsMissingRequiredDependency() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent(".ContentPatcher")
        let expandedURL = install.modDirectoryURL.appendingPathComponent("StardewValleyExpanded")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: expandedURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: contentPatcherURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Stardew Valley Expanded",
            to: expandedURL,
            uniqueID: "FlashShifter.StardewValleyExpandedCP",
            contentPackForUniqueID: "Pathoschild.ContentPatcher"
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first {
                $0.displayName == "Stardew Valley Expanded"
            }
        )

        XCTAssertEqual(mod.missingRequiredDependencyIDs, ["Pathoschild.ContentPatcher"])
        XCTAssertEqual(mod.missingRequiredDependencies.first?.problem, .disabled)
        XCTAssertEqual(mod.missingRequiredDependenciesText, "Missing required: Content Patcher is disabled")
    }

    func testFlagsOutdatedContentPackHostAsMissingRequiredDependency() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let contentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let expandedURL = install.modDirectoryURL.appendingPathComponent("StardewValleyExpanded")

        try FileManager.default.createDirectory(at: contentPatcherURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: expandedURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: contentPatcherURL,
            version: "1.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Stardew Valley Expanded",
            to: expandedURL,
            uniqueID: "FlashShifter.StardewValleyExpandedCP",
            contentPackForUniqueID: "Pathoschild.ContentPatcher",
            contentPackForMinimumVersion: "2.0.0"
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first {
                $0.displayName == "Stardew Valley Expanded"
            }
        )

        XCTAssertEqual(mod.missingRequiredDependencyIDs, ["Pathoschild.ContentPatcher"])
        XCTAssertEqual(mod.missingRequiredDependencies.first?.problem, .versionTooOld)
        XCTAssertEqual(
            mod.missingRequiredDependenciesText,
            "Missing required: Content Patcher 1.0.0 is older than required 2.0.0"
        )
    }

    func testClearsMissingRequiredDependenciesWhenEnabledDependencyExists() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackC")
        let dependencyURL = install.modDirectoryURL.appendingPathComponent("FrameworkRequired")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dependencyURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack C",
            to: modURL,
            uniqueID: "Author.PackC",
            dependencies: [("Framework.Required", true)]
        )
        try writeManifest(
            name: "Framework Required",
            to: dependencyURL,
            uniqueID: "Framework.Required"
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "PackC" })
        )

        XCTAssertFalse(mod.hasMissingRequiredDependencies)
        XCTAssertEqual(mod.missingRequiredDependencyIDs, [])
    }

    func testClearsMissingOptionalDependenciesWhenEnabledOptionalExists() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("PackD")
        let dependencyURL = install.modDirectoryURL.appendingPathComponent("FrameworkOptional")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dependencyURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Pack D",
            to: modURL,
            uniqueID: "Author.PackD",
            dependencies: [("Framework.Optional", false)]
        )
        try writeManifest(
            name: "Framework Optional",
            to: dependencyURL,
            uniqueID: "Framework.Optional"
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first(where: { $0.folderName == "PackD" })
        )

        XCTAssertFalse(mod.hasMissingOptionalDependencies)
        XCTAssertEqual(mod.missingOptionalDependencyIDs, [])
    }

    func testDisablesAndEnablesWithDotPrefix() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let mod = try XCTUnwrap(ModLibrary.scan(install: install).first)
        let disabledURL = try ModLibrary.setEnabled(
            mod,
            enabled: false,
            install: install
        )

        XCTAssertEqual(disabledURL.lastPathComponent, ".ContentPatcher")

        let disabledMod = try XCTUnwrap(ModLibrary.scan(install: install).first)
        let enabledURL = try ModLibrary.setEnabled(
            disabledMod,
            enabled: true,
            install: install
        )

        XCTAssertEqual(enabledURL.lastPathComponent, "ContentPatcher")
    }

    func testScanReportsFoldersWithoutManifestAsInvalid() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let validURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let invalidURL = install.modDirectoryURL.appendingPathComponent("Read Me")

        try FileManager.default.createDirectory(at: validURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: invalidURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: validURL)

        let result = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(result.mods.map(\.displayName), ["Content Patcher"])
        XCTAssertEqual(result.invalidFolders.map(\.folderName), ["Read Me"])
        XCTAssertEqual(result.invalidFolders.first?.reason, AppStrings.Problems.missingManifest)
    }

    func testEnableRejectsExistingEnabledCopy() throws {
        let install = try makeInstall()
        let enabledURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let disabledURL = install.modDirectoryURL.appendingPathComponent(".ContentPatcher")

        try FileManager.default.createDirectory(at: enabledURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: enabledURL)
        try writeManifest(name: "Content Patcher", to: disabledURL)

        let disabledMod = try XCTUnwrap(
            ModLibrary.scan(install: install).first { !$0.isEnabled }
        )

        XCTAssertThrowsError(
            try ModLibrary.setEnabled(
                disabledMod,
                enabled: true,
                install: install
            )
        ) { error in
            guard case .hasEnabledAndDisabledCopies(let folderName) = error as? ModLibraryError else {
                XCTFail("Expected hasEnabledAndDisabledCopies error, got \(error).")
                return
            }

            XCTAssertEqual(folderName, "ContentPatcher")
        }
    }

    /// Problems lists copies of a mod, but not a file or a different mod.
    func testTurningOffNamesWhatElseHasTheName() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install, folderName: "Shared")
        try makeInstalledMod(name: "Charlie", in: install, folderName: "Shared", enabled: false)
        try Data().write(to: install.modDirectoryURL.appendingPathComponent(".Alpha"))

        for mod in try ModLibrary.scan(install: install) where mod.isEnabled {
            XCTAssertThrowsError(try ModLibrary.setEnabled(mod, enabled: false, install: install)) { error in
                guard case .destinationExists(let url) = error as? ModLibraryError else {
                    return XCTFail("Expected destinationExists error, got \(error).")
                }
                XCTAssertEqual(url.lastPathComponent, "." + mod.folderName)
            }
        }
    }

    func testInstallsSelectedModFolder() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let modURL = downloadsURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let installResult = try ModLibrary.installMods(from: [modURL], into: install)

        XCTAssertEqual(installResult.installedURLs.map(\.lastPathComponent), ["ContentPatcher"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ContentPatcher")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
    }

    func testInstallsNestedManifestFolderInsteadOfWrapperFolder() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("Mod Download")
        let wrapperURL = packageURL.appendingPathComponent("Wrapper Folder")
        let modURL = wrapperURL.appendingPathComponent("ActualMod")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Actual Mod", to: modURL)
        try "Ignore me".write(
            to: packageURL.appendingPathComponent("README.txt"),
            atomically: true,
            encoding: .utf8
        )

        let installResult = try ModLibrary.installMods(from: [packageURL], into: install)

        XCTAssertEqual(installResult.installedURLs.map(\.lastPathComponent), ["ActualMod"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ActualMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent("Wrapper Folder").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent("README.txt").path
            )
        )
    }

    func testInstallsWrappedModFolderFromZipArchive() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("Archive Contents")
        let modURL = packageURL
            .appendingPathComponent("Outer Wrapper")
            .appendingPathComponent("ActualMod")
        let zipURL = downloadsURL.appendingPathComponent("ModDownload.zip")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Actual Mod", to: modURL)
        try "Ignore me".write(
            to: packageURL.appendingPathComponent("README.txt"),
            atomically: true,
            encoding: .utf8
        )
        try makeZip(from: packageURL, to: zipURL)

        let installResult = try ModLibrary.installMods(from: [zipURL], into: install)

        XCTAssertEqual(installResult.installedURLs.map(\.lastPathComponent), ["ActualMod"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ActualMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent("Outer Wrapper").path
            )
        )
    }

    func testInstallsMultipleModFoldersFromZipArchive() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("Stardew Valley Expanded Package")
        let wrapperURL = packageURL.appendingPathComponent("Stardew Valley Expanded")
        let expandedURL = wrapperURL.appendingPathComponent("Stardew Valley Expanded")
        let farmURL = wrapperURL.appendingPathComponent("Grandpa's Farm")
        let supportURL = wrapperURL.appendingPathComponent("Expanded Preconditions Utility")
        let zipURL = downloadsURL.appendingPathComponent("StardewValleyExpanded.zip")

        try FileManager.default.createDirectory(at: expandedURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: farmURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: supportURL, withIntermediateDirectories: true)
        try writeManifest(name: "Stardew Valley Expanded", to: expandedURL)
        try writeManifest(name: "Grandpa's Farm", to: farmURL)
        try writeManifest(name: "Expanded Preconditions Utility", to: supportURL)
        try "Installation notes".write(
            to: wrapperURL.appendingPathComponent("README.txt"),
            atomically: true,
            encoding: .utf8
        )
        try makeZip(from: packageURL, to: zipURL)

        let installResult = try ModLibrary.installMods(from: [zipURL], into: install)

        XCTAssertEqual(
            Set(installResult.installedURLs.map(\.lastPathComponent)),
            [
                "Expanded Preconditions Utility",
                "Grandpa's Farm",
                "Stardew Valley Expanded"
            ]
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("Stardew Valley Expanded")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("Grandpa's Farm")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("Expanded Preconditions Utility")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("Stardew Valley Expanded Package")
                    .path
            )
        )
    }

    func testInstallsZipWithManifestAtArchiveRootUsingZipFileName() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("Archive Contents")
        let zipURL = downloadsURL.appendingPathComponent("RootPackedMod.zip")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Root Packed Mod", to: packageURL)
        try makeZip(from: packageURL, to: zipURL)

        let installResult = try ModLibrary.installMods(from: [zipURL], into: install)

        XCTAssertEqual(installResult.installedURLs.map(\.lastPathComponent), ["RootPackedMod"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("RootPackedMod")
                    .appendingPathComponent("manifest.json")
                    .path
                )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("RootPackedMod")
                    .appendingPathComponent(
                        ModImportSecurity.extractionMarkerFileName
                    )
                    .path
            )
        )
    }

    func testPreviewedZipsWithManifestAtArchiveRootKeepTheirOwnNames() throws {
        let install = makeInstall(modsDirectory: try makeModsDirectory())
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let zipURLs = try ["FirstMod", "SecondMod"].map { name in
            let packageURL = downloadsURL.appendingPathComponent("\(name) Package")
            try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
            try writeManifest(name: name, to: packageURL, uniqueID: "Test.\(name)")
            let zipURL = downloadsURL.appendingPathComponent("\(name).zip")
            try makeZip(from: packageURL, to: zipURL)
            return zipURL
        }

        // One after the other, then again together: neither may take the other's place.
        for selection in [[zipURLs[0]], [zipURLs[1]], zipURLs] {
            let preview = try ModLibrary.previewImport(from: selection, into: install)
            defer {
                ModLibrary.discardImportPreview(preview)
            }
            let installResult = try ModLibrary.installPreview(preview, into: install)
            XCTAssertEqual(
                installResult.installedURLs.map(\.lastPathComponent),
                preview.items.map(\.destinationFolderName)
            )
        }

        XCTAssertEqual(
            try ModLibrary.scan(install: install).map(\.folderName).sorted(),
            ["FirstMod", "SecondMod"]
        )
    }

    func testOnlyOneImportReplacesTheSameInstalledMod() throws {
        let install = makeInstall(modsDirectory: try makeModsDirectory())
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        let sameIDURL = temporaryDirectory.appendingPathComponent("Copy1/Renamed")
        let sameFolderURL = temporaryDirectory.appendingPathComponent("Copy2/Alpha")
        for (url, version, uniqueID) in [
            (installedURL, "1.0.0", "Test.Alpha"),
            (sameIDURL, "2.0.0", "Test.Alpha"),
            (sameFolderURL, "2.0.0", "")
        ] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try writeManifest(name: "Alpha", to: url, version: version, uniqueID: uniqueID)
        }

        let preview = try ModLibrary.previewImport(from: [sameIDURL, sameFolderURL], into: install)
        XCTAssertEqual(preview.items.map(\.action), [.update, .duplicateInSelection])

        let installResult = try ModLibrary.installMods(
            from: [sameIDURL, sameFolderURL],
            into: install,
            replacementPolicy: .replaceExisting
        )
        XCTAssertEqual(installResult.updated.map(\.installedVersion), ["2.0.0"])
        XCTAssertEqual(installResult.skipped.map(\.reason), [.duplicateInSelection])
        XCTAssertEqual(
            try ModLibrary.scan(install: install).map(\.manifest?.uniqueID),
            ["Test.Alpha"]
        )
    }

    func testAddingADifferentModWithTheSameFolderNameKeepsBoth() throws {
        for isInstalledModEnabled in [true, false] {
            let install = makeInstall(
                modsDirectory: temporaryDirectory
                    .appendingPathComponent("Mods \(isInstalledModEnabled)", isDirectory: true)
            )
            let installedURL = try makeInstalledMod(
                name: "Apples",
                in: install,
                folderName: "Fruit",
                enabled: isInstalledModEnabled,
                version: "1.0.0",
                uniqueID: "Test.Apples"
            )
            let installedConfigURL = installedURL.appendingPathComponent("config.json")
            try Data("apples".utf8).write(to: installedConfigURL)
            let downloadsURL = temporaryDirectory
                .appendingPathComponent("Downloads \(isInstalledModEnabled)", isDirectory: true)
            let sourceURLs = try ["Pears", "Plums"].map { name in
                try makeModPackage(
                    name: name,
                    in: downloadsURL.appendingPathComponent(name, isDirectory: true),
                    folderName: "Fruit",
                    version: "2.0.0",
                    uniqueID: "Test.\(name)"
                )
            }

            for (sourceURL, folderName) in zip(sourceURLs, ["Fruit 2", "Fruit 3"]) {
                let preview = try ModLibrary.previewImport(from: [sourceURL], into: install)
                defer {
                    ModLibrary.discardImportPreview(preview)
                }
                XCTAssertEqual(preview.items.map(\.action), [.install])
                XCTAssertEqual(preview.items.map(\.destinationFolderName), [folderName])

                let installResult = try ModLibrary.installPreview(preview, into: install)
                XCTAssertEqual(installResult.installedURLs.map(\.lastPathComponent), [folderName])
                XCTAssertTrue(installResult.updated.isEmpty)
                XCTAssertFalse(
                    FileManager.default.fileExists(
                        atPath: install.modDirectoryURL
                            .appendingPathComponent(folderName)
                            .appendingPathComponent("config.json")
                            .path
                    )
                )
            }

            XCTAssertEqual(try Data(contentsOf: installedConfigURL), Data("apples".utf8))
            XCTAssertEqual(
                Set(try ModLibrary.scan(install: install).map(\.manifest?.uniqueID)),
                ["Test.Apples", "Test.Pears", "Test.Plums"]
            )
        }
    }

    func testAddingDifferentModsWithTheSameFolderNameTogetherKeepsBoth() throws {
        let install = try makeInstall()
        let sourceURLs = try ["Apples", "Pears"].map { name in
            try makeModPackage(
                name: name,
                in: temporaryDirectory.appendingPathComponent("Downloads/\(name)", isDirectory: true),
                folderName: "Fruit",
                uniqueID: "Test.\(name)"
            )
        }

        let preview = try ModLibrary.previewImport(from: sourceURLs, into: install)
        defer {
            ModLibrary.discardImportPreview(preview)
        }
        XCTAssertEqual(preview.items.map(\.action), [.install, .install])
        XCTAssertEqual(preview.items.map(\.destinationFolderName), ["Fruit", "Fruit 2"])

        let installResult = try ModLibrary.installPreview(preview, into: install)
        XCTAssertTrue(installResult.skipped.isEmpty)
        XCTAssertEqual(
            Set(try ModLibrary.scan(install: install).map(\.manifest?.uniqueID)),
            ["Test.Apples", "Test.Pears"]
        )
    }

    func testInstallUpdatesExistingModWhenSelectedVersionIsNewer() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let sourceURL = downloadsURL.appendingPathComponent("RenamedContentPatcher")
        let existingURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: existingURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: sourceURL,
            version: "1.10.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Content Patcher",
            to: existingURL,
            version: "1.2.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let installResult = try ModLibrary.installMods(from: [sourceURL], into: install)

        XCTAssertTrue(installResult.installed.isEmpty)
        XCTAssertTrue(installResult.skipped.isEmpty)
        let update = try XCTUnwrap(installResult.updated.first)
        XCTAssertEqual(update.displayName, "Content Patcher")
        XCTAssertEqual(update.previousVersion, "1.2.0")
        XCTAssertEqual(update.installedVersion, "1.10.0")
        assertSameFileURL(update.destinationURL, existingURL)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: existingURL.appendingPathComponent("manifest.json").path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: update.archivedURL.appendingPathComponent("manifest.json").path
            )
        )

        let updatedMod = try XCTUnwrap(ModLibrary.scan(install: install).first)
        XCTAssertEqual(updatedMod.versionText, "1.10.0")
    }

    func testUpdateReplacesTheCopyInUse() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        // The order that macOS lists folders in isn't fixed, so the copy that is
        // on has an older one on either side of it.
        for (folderName, version) in [
            (".A Fruit", "1.0.0"), ("Fruit", "1.5.0"), (".Z Fruit", "1.0.0"), (".Fruit", "3.0.0")
        ] {
            let modURL = modsDirectory.appendingPathComponent(folderName)
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: "Fruit", to: modURL, version: version, uniqueID: "Test.Fruit")
        }
        let locations = ModInstalledCatalog.locations(in: modsDirectory, fileManager: .default)
        XCTAssertEqual(locations.count, 4)

        for installedMods in [locations, locations.reversed()] {
            // By ID, and by folder name when the new copy has no ID.
            for uniqueID in ["Test.Fruit".normalizedDependencyID, nil] {
                let match = ModInstalledCatalog.matchingInstalledMod(
                    normalizedUniqueID: uniqueID,
                    destinationToken: "Fruit".normalizedFolderToken,
                    installedMods: installedMods
                )
                XCTAssertEqual(match?.folderName, "Fruit")
            }
        }

        let sourceURL = temporaryDirectory.appendingPathComponent("Downloads/Fruit")
        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: true)
        try writeManifest(name: "Fruit", to: sourceURL, version: "2.0.0", uniqueID: "Test.Fruit")
        let result = try ModLibrary.installMods(from: [sourceURL], into: install)

        XCTAssertEqual(result.updated.map(\.previousVersion), ["1.5.0"])
        let versions = Dictionary(
            uniqueKeysWithValues: try ModLibrary.scan(install: install).map { ($0.folderName, $0.versionText) }
        )
        XCTAssertEqual(
            versions,
            [".A Fruit": "1.0.0", "Fruit": "2.0.0", ".Z Fruit": "1.0.0", ".Fruit": "3.0.0"]
        )
    }

    func testPreviewImportClassifiesInstallUpdateReinstallDowngradeAndDuplicate() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let newSourceURL = downloadsURL.appendingPathComponent("NewMod")
        let updateSourceURL = downloadsURL.appendingPathComponent("RenamedContentPatcher")
        let reinstallSourceURL = downloadsURL.appendingPathComponent("LookupAnything")
        let downgradeSourceURL = downloadsURL.appendingPathComponent("Automate")
        let duplicateSourceURL = downloadsURL.appendingPathComponent("DuplicateNewMod")
        let existingContentPatcherURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let existingLookupURL = install.modDirectoryURL.appendingPathComponent("LookupAnything")
        let existingAutomateURL = install.modDirectoryURL.appendingPathComponent("Automate")

        for url in [
            newSourceURL,
            updateSourceURL,
            reinstallSourceURL,
            downgradeSourceURL,
            duplicateSourceURL,
            existingContentPatcherURL,
            existingLookupURL,
            existingAutomateURL
        ] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        try writeManifest(name: "New Mod", to: newSourceURL, version: "1.0.0", uniqueID: "Example.NewMod")
        try writeManifest(name: "New Mod", to: duplicateSourceURL, version: "1.0.0", uniqueID: "Example.NewMod")
        try writeManifest(name: "Content Patcher", to: updateSourceURL, version: "2.0.0", uniqueID: "Pathoschild.ContentPatcher")
        try writeManifest(name: "Content Patcher", to: existingContentPatcherURL, version: "1.0.0", uniqueID: "Pathoschild.ContentPatcher")
        try writeManifest(name: "Lookup Anything", to: reinstallSourceURL, version: "1.0.0", uniqueID: "Pathoschild.LookupAnything")
        try writeManifest(name: "Lookup Anything", to: existingLookupURL, version: "1.0.0", uniqueID: "Pathoschild.LookupAnything")
        try writeManifest(name: "Automate", to: downgradeSourceURL, version: "1.0.0", uniqueID: "Pathoschild.Automate")
        try writeManifest(name: "Automate", to: existingAutomateURL, version: "2.0.0", uniqueID: "Pathoschild.Automate")

        let preview = try ModLibrary.previewImport(
            from: [
                newSourceURL,
                updateSourceURL,
                reinstallSourceURL,
                downgradeSourceURL,
                duplicateSourceURL
            ],
            into: install
        )
        let actionsByName = Dictionary(uniqueKeysWithValues: preview.items.map { ($0.sourceURL.lastPathComponent, $0.action) })

        XCTAssertEqual(actionsByName["NewMod"], .install)
        XCTAssertEqual(actionsByName["RenamedContentPatcher"], .update)
        XCTAssertEqual(actionsByName["LookupAnything"], .reinstall)
        XCTAssertEqual(actionsByName["Automate"], .downgrade)
        XCTAssertEqual(actionsByName["DuplicateNewMod"], .duplicateInSelection)
        XCTAssertEqual(preview.installableItems.count, 4)
    }

    func testInstallPreviewUsesStagedZipContents() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("Package")
        let modURL = packageURL.appendingPathComponent("ExampleMod")
        let zipURL = downloadsURL.appendingPathComponent("ExampleMod.zip")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Example Mod",
            to: modURL,
            version: "1.0.0",
            uniqueID: "Example.Mod"
        )
        try makeZip(from: packageURL, to: zipURL)

        let preview = try ModLibrary.previewImport(from: [zipURL], into: install)
        defer {
            ModLibrary.discardImportPreview(preview)
        }
        try FileManager.default.removeItem(at: zipURL)

        let installResult = try ModLibrary.installPreview(preview, into: install)

        XCTAssertEqual(installResult.installed.map(\.displayName), ["Example Mod"])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ExampleMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
    }

    func testInstallCanReplaceExistingModWhenRequested() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let sourceURL = downloadsURL.appendingPathComponent("ContentPatcher")
        let existingURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: existingURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: sourceURL,
            version: "1.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Content Patcher",
            to: existingURL,
            version: "2.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let installResult = try ModLibrary.installMods(
            from: [sourceURL],
            into: install,
            replacementPolicy: .replaceExisting
        )

        let replacement = try XCTUnwrap(installResult.updated.first)
        XCTAssertEqual(replacement.replacementKind, .downgrade)
        XCTAssertEqual(replacement.previousVersion, "2.0.0")
        XCTAssertEqual(replacement.installedVersion, "1.0.0")
        XCTAssertTrue(FileManager.default.fileExists(atPath: replacement.archivedURL.appendingPathComponent("manifest.json").path))
        XCTAssertEqual(try XCTUnwrap(ModLibrary.scan(install: install).first).versionText, "1.0.0")
    }

    func testInstallSkipsSelectedFolderThatIsAlreadyInstalled() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let existingURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: existingURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: existingURL,
            version: "2.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let preview = try ModLibrary.previewImport(from: [existingURL], into: install)
        let installResult = try ModLibrary.installMods(
            from: [existingURL],
            into: install,
            replacementPolicy: .replaceExisting
        )

        XCTAssertEqual(preview.items.first?.action, .alreadyInstalled)
        XCTAssertFalse(preview.canInstall)
        XCTAssertTrue(installResult.installed.isEmpty)
        XCTAssertTrue(installResult.updated.isEmpty)
        XCTAssertEqual(installResult.skipped.first?.reason, .alreadyInstalled)
        XCTAssertEqual(try XCTUnwrap(ModLibrary.scan(install: install).first).versionText, "2.0.0")
    }

    func testInstallSkipsExistingDisabledCopy() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let sourceURL = downloadsURL.appendingPathComponent("ContentPatcher")
        let existingDisabledURL = install.modDirectoryURL.appendingPathComponent(".ContentPatcher")

        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: existingDisabledURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: sourceURL)
        try writeManifest(name: "Content Patcher", to: existingDisabledURL)

        let installResult = try ModLibrary.installMods(from: [sourceURL], into: install)

        XCTAssertTrue(installResult.installed.isEmpty)
        XCTAssertTrue(installResult.updated.isEmpty)
        XCTAssertEqual(installResult.skipped.count, 1)
        XCTAssertEqual(installResult.skipped.first?.displayName, "Content Patcher")
        XCTAssertEqual(installResult.skipped.first?.reason, .alreadyInstalled)
        assertSameFileURL(
            try XCTUnwrap(installResult.skipped.first?.existingURL),
            existingDisabledURL
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent("ContentPatcher").path
            )
        )
    }

    func testInstallSkipsDuplicateCopiesInSameBatch() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let enabledSourceURL = downloadsURL.appendingPathComponent("ContentPatcher")
        let disabledSourceURL = downloadsURL.appendingPathComponent(".ContentPatcher")

        try FileManager.default.createDirectory(at: enabledSourceURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledSourceURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: enabledSourceURL)
        try writeManifest(name: "Content Patcher", to: disabledSourceURL)

        let installResult = try ModLibrary.installMods(
            from: [enabledSourceURL, disabledSourceURL],
            into: install
        )

        XCTAssertEqual(installResult.installed.map(\.displayName), ["Content Patcher"])
        XCTAssertEqual(installResult.skipped.map(\.reason), [.duplicateInSelection])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ContentPatcher")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL.appendingPathComponent(".ContentPatcher").path
            )
        )
    }

    func testInstallSkipsExistingModAndInstallsOtherSelections() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let newModURL = downloadsURL.appendingPathComponent("NewMod")
        let conflictingModURL = downloadsURL.appendingPathComponent("ContentPatcher")
        let existingModURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: newModURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: conflictingModURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: existingModURL, withIntermediateDirectories: true)
        try writeManifest(name: "New Mod", to: newModURL)
        try writeManifest(name: "Content Patcher", to: conflictingModURL)
        try writeManifest(name: "Content Patcher", to: existingModURL)

        let installResult = try ModLibrary.installMods(
            from: [newModURL, conflictingModURL],
            into: install
        )

        XCTAssertEqual(installResult.installed.map(\.displayName), ["New Mod"])
        XCTAssertEqual(installResult.skipped.map(\.displayName), ["Content Patcher"])
        XCTAssertEqual(installResult.skipped.map(\.reason), [.alreadyInstalled])
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("NewMod")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
    }

    func testRestoresDeletedArchivedMod() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL, version: "1.0.0")
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted
        )
        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: install.archivedModsDirectoryURL).first)

        let restoreResults = try ModLibrary.restoreArchivedMods([archivedMod], into: install)

        XCTAssertEqual(restoreResults.count, 1)
        XCTAssertEqual(restoreResults.first?.displayName, "Content Patcher")
        XCTAssertNil(restoreResults.first?.archivedCurrentURL)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: install.modDirectoryURL
                    .appendingPathComponent("ContentPatcher")
                    .appendingPathComponent("manifest.json")
                    .path
            )
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    func testArchiveListsAndRestoresAModThatWasOff() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, enabled: false)
        let mod = try XCTUnwrap(ModLibrary.scan(install: install).first)

        _ = try ModLibrary.archive(mod, into: install)

        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(archivedMods.map(\.displayName), ["Alpha"])
        let summary = try ModArchive.summary(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(summary.archivedModCount, 1)

        _ = try ModLibrary.restoreArchivedMods(archivedMods, into: install)

        XCTAssertEqual(
            modEnabledStates(in: try ModLibrary.scan(install: install)),
            ["Alpha": false]
        )
    }

    func testArchiveListsAModWithItsManifestInASubfolder() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("Wrapper", isDirectory: true)
        try makeModPackage(name: "Alpha", in: modURL)
        let mod = try XCTUnwrap(ModLibrary.scan(install: install).first)

        _ = try ModLibrary.archive(mod, into: install)

        let archivedMod = try XCTUnwrap(
            ModArchive.archivedMods(in: install.archivedModsDirectoryURL).first
        )
        XCTAssertEqual(archivedMod.folderName, "Wrapper")
        XCTAssertEqual(archivedMod.manifest, mod.manifest)
    }

    func testArchiveSizeIncludesModsThatWereOff() throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install, enabled: false)
        let mod = try XCTUnwrap(ModLibrary.scan(install: install).first)
        let assetData = Data(repeating: 0, count: 256 * 1_024)
        try assetData.write(to: mod.url.appendingPathComponent("Assets.bin"))

        _ = try ModLibrary.archive(mod, into: install)

        let summary = try ModArchive.summary(in: install.archivedModsDirectoryURL)
        XCTAssertGreaterThanOrEqual(summary.totalByteCount, Int64(assetData.count))
    }

    func testDeletesArchivedModAndRemovesEmptyContainer() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL, version: "1.0.0")
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted
        )
        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: install.archivedModsDirectoryURL).first)

        let deletedCount = try ModLibrary.deleteArchivedMods(
            [archivedMod],
            in: install
        )

        XCTAssertEqual(deletedCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedMod.containerURL.path))
        XCTAssertTrue(try ModArchive.archivedMods(in: install.archivedModsDirectoryURL).isEmpty)
    }

    func testDeleteArchivedModsRefusesModOutsideArchiveDirectory() throws {
        let install = try makeInstall()
        let archiveContainerURL = install.archivedModsDirectoryURL
            .appendingPathComponent("2026-06-20T12-00-00Z-deleted", isDirectory: true)
        let outsideContainerURL = temporaryDirectory
            .appendingPathComponent("Outside Archive", isDirectory: true)
        let outsideModURL = outsideContainerURL.appendingPathComponent("OutsideMod", isDirectory: true)
        try FileManager.default.createDirectory(at: archiveContainerURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideModURL, withIntermediateDirectories: true)

        let forgedArchivedMod = ArchivedModInfo(
            url: outsideModURL,
            containerURL: archiveContainerURL,
            folderName: "OutsideMod",
            reason: .deleted,
            archivedDate: Date(timeIntervalSince1970: 1_750_000_000),
            manifest: nil
        )

        XCTAssertThrowsError(
            try ModLibrary.deleteArchivedMods(
                [forgedArchivedMod],
                in: install
            )
        ) { error in
            XCTAssertEqual(error as? ModLibraryError, .archivedModOutsideArchive(outsideModURL))
        }
        XCTAssertTrue(FileManager.default.directoryExists(at: outsideModURL))
        XCTAssertTrue(FileManager.default.directoryExists(at: archiveContainerURL))
    }

    func testDeleteArchivedModsRefusesContainerOutsideArchiveDirectory() throws {
        let install = try makeInstall()
        let outsideContainerURL = temporaryDirectory
            .appendingPathComponent("Outside Archive", isDirectory: true)
        let outsideModURL = outsideContainerURL.appendingPathComponent("OutsideMod", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideModURL, withIntermediateDirectories: true)

        let forgedArchivedMod = ArchivedModInfo(
            url: outsideModURL,
            containerURL: outsideContainerURL,
            folderName: "OutsideMod",
            reason: .deleted,
            archivedDate: Date(timeIntervalSince1970: 1_750_000_000),
            manifest: nil
        )

        XCTAssertThrowsError(
            try ModLibrary.deleteArchivedMods(
                [forgedArchivedMod],
                in: install
            )
        ) { error in
            XCTAssertEqual(error as? ModLibraryError, .archivedModOutsideArchive(outsideModURL))
        }
        XCTAssertTrue(FileManager.default.directoryExists(at: outsideModURL))
        XCTAssertTrue(FileManager.default.directoryExists(at: outsideContainerURL))
    }

    func testRestoreArchivedModReplacesCurrentCopyAndArchivesCurrentCopy() throws {
        let install = try makeInstall()
        let currentURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let archiveContainerURL = install.archivedModsDirectoryURL
            .appendingPathComponent("2026-06-05T12-00-00Z-updated", isDirectory: true)
        let archivedURL = archiveContainerURL.appendingPathComponent("ContentPatcher")

        try FileManager.default.createDirectory(at: currentURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archivedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: currentURL, version: "2.0.0")
        try writeManifest(name: "Content Patcher", to: archivedURL, version: "1.0.0")
        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: install.archivedModsDirectoryURL).first)

        let restoreResults = try ModLibrary.restoreArchivedMods([archivedMod], into: install)

        let restoreResult = try XCTUnwrap(restoreResults.first)
        let archivedCurrentURL = try XCTUnwrap(restoreResult.archivedCurrentURL)
        let restoredManifest = try Data(
            contentsOf: currentURL.appendingPathComponent("manifest.json")
        )
        let archivedCurrentManifest = try Data(
            contentsOf: archivedCurrentURL.appendingPathComponent("manifest.json")
        )

        XCTAssertEqual(
            try JSONDecoder().decode(ModManifest.self, from: restoredManifest).version,
            "1.0.0"
        )
        XCTAssertEqual(
            try JSONDecoder().decode(ModManifest.self, from: archivedCurrentManifest).version,
            "2.0.0"
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedURL.path))
    }

    func testRestoringAModLeavesADifferentOneWithTheSameFolderNameInPlace() throws {
        for isInstalledModEnabled in [true, false] {
            let install = makeInstall(
                modsDirectory: temporaryDirectory
                    .appendingPathComponent("Mods \(isInstalledModEnabled)", isDirectory: true)
            )
            let installedURL = try makeInstalledMod(
                name: "Pears",
                in: install,
                folderName: "Fruit",
                enabled: isInstalledModEnabled,
                uniqueID: "Test.Pears"
            )
            let archiveDirectory = temporaryDirectory
                .appendingPathComponent("Archive \(isInstalledModEnabled)", isDirectory: true)
            let archivedURL = try makeModPackage(
                name: "Apples",
                in: archiveDirectory.appendingPathComponent("2026-06-05T12-00-00Z-deleted", isDirectory: true),
                folderName: "Fruit",
                uniqueID: "Test.Apples"
            )
            let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: archiveDirectory).first)

            XCTAssertThrowsError(
                try ModLibrary.restoreArchivedMods(
                    [archivedMod],
                    into: install,
                    archiveDirectory: archiveDirectory
                )
            ) { error in
                guard case ModLibraryError.destinationExists(let url) = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
                assertSameFileURL(url, installedURL)
            }
            XCTAssertEqual(
                try ModLibrary.scan(install: install).map(\.manifest?.uniqueID),
                ["Test.Pears"]
            )
            XCTAssertTrue(FileManager.default.fileExists(atPath: archivedURL.path))
        }
    }

    func testRestoringTwoModsWithTheSameFolderNameTogetherMovesNeither() throws {
        let install = try makeInstall()
        for (name, isEnabled) in [("Apples", true), ("Pears", false)] {
            try makeInstalledMod(name: name, in: install, folderName: "Fruit", enabled: isEnabled)
            _ = try ModLibrary.archiveCopies(ModLibrary.scan(install: install), into: install)
        }
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        XCTAssertEqual(Set(archivedMods.map(\.displayName)), ["Apples", "Pears"])

        XCTAssertThrowsError(try ModLibrary.restoreArchivedMods(archivedMods, into: install))

        XCTAssertTrue(try ModLibrary.scan(install: install).isEmpty)
        XCTAssertEqual(try ModArchive.archivedMods(in: install.archivedModsDirectoryURL).count, 2)
    }

    func testPreviousVersionMatchesSelectedModByUniqueID() throws {
        let install = try makeInstall()
        let currentURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let olderArchiveContainerURL = install.archivedModsDirectoryURL
            .appendingPathComponent("2026-06-04T12-00-00Z-updated", isDirectory: true)
        let newerArchiveContainerURL = install.archivedModsDirectoryURL
            .appendingPathComponent("2026-06-05T12-00-00Z-updated", isDirectory: true)
        let otherArchiveContainerURL = install.archivedModsDirectoryURL
            .appendingPathComponent("2026-06-06T12-00-00Z-updated", isDirectory: true)
        let olderArchivedURL = olderArchiveContainerURL.appendingPathComponent("ContentPatcher")
        let newerArchivedURL = newerArchiveContainerURL.appendingPathComponent("ContentPatcher")
        let otherArchivedURL = otherArchiveContainerURL.appendingPathComponent("OtherMod")

        try FileManager.default.createDirectory(at: currentURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: olderArchivedURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: newerArchivedURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: otherArchivedURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: currentURL,
            version: "3.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Content Patcher",
            to: olderArchivedURL,
            version: "1.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Content Patcher",
            to: newerArchivedURL,
            version: "2.0.0",
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(name: "Other Mod", to: otherArchivedURL, version: "9.0.0", uniqueID: "Other.Mod")

        let currentMod = try XCTUnwrap(ModLibrary.scan(install: install).first)
        let archivedMods = try ModArchive.archivedMods(in: install.archivedModsDirectoryURL)
        let previousVersion = try XCTUnwrap(ModArchive.previousVersion(for: currentMod, in: archivedMods))

        XCTAssertEqual(previousVersion.versionText, "2.0.0")
        assertSameFileURL(previousVersion.url, newerArchivedURL)
    }

    func testInsightsDetectDuplicateInstalledModsByUniqueID() throws {
        let install = try makeInstall()
        let firstURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        let secondURL = install.modDirectoryURL.appendingPathComponent("ContentPatcherCopy")
        try FileManager.default.createDirectory(at: firstURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Content Patcher",
            to: firstURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )
        try writeManifest(
            name: "Content Patcher Copy",
            to: secondURL,
            uniqueID: "Pathoschild.ContentPatcher"
        )

        let duplicateGroups = ModManagerInsights.duplicateGroups(in: try ModLibrary.scan(install: install))

        XCTAssertEqual(duplicateGroups.count, 1)
        XCTAssertEqual(duplicateGroups.first?.mods.map(\.folderName), ["ContentPatcher", "ContentPatcherCopy"])
    }

    func testInsightsCompareModSetToCurrentModState() throws {
        let install = try makeInstall()
        let enabledURL = install.modDirectoryURL.appendingPathComponent("EnabledMod")
        let disabledURL = install.modDirectoryURL.appendingPathComponent(".DisabledMod")
        try FileManager.default.createDirectory(at: enabledURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disabledURL, withIntermediateDirectories: true)
        try writeManifest(name: "Enabled Mod", to: enabledURL)
        try writeManifest(name: "Disabled Mod", to: disabledURL)
        let mods = try ModLibrary.scan(install: install)
        let set = ModSet(
            id: "test",
            name: "Opposite",
            disabledFolderNames: ["EnabledMod"],
        )

        let comparison = ModManagerInsights.comparison(for: set, currentMods: mods)

        XCTAssertEqual(comparison.enableCount, 1)
        XCTAssertEqual(comparison.disableCount, 1)
        XCTAssertEqual(comparison.differences.map { $0.mod.displayName }, ["Disabled Mod", "Enabled Mod"])
        XCTAssertEqual(comparison.differences.map(\.change), [.enable, .disable])
    }

    func testArchiveSummaryCountsArchivedModsAndSize() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let archiveDate = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-05T12:00:00Z"))
        _ = try ModArchive.archive(
            modURL,
            into: install,
            reason: .deleted,
            date: archiveDate
        )

        let summary = try ModArchive.summary(in: install.archivedModsDirectoryURL)

        XCTAssertEqual(summary.archivedModCount, 1)
        XCTAssertGreaterThan(summary.totalByteCount, 0)
        XCTAssertEqual(summary.oldestArchiveDate, archiveDate)
        XCTAssertEqual(summary.newestArchiveDate, archiveDate)
    }

    func testReadsManifestFieldsWhateverTheirLetterCase() throws {
        let manifest = try XCTUnwrap(ModManifestReader.decodeManifest(from: Data("""
        {
            "name": "Odd Case",
            "VERSION": "1.2.3",
            "UniqueId": "Test.OddCase",
            "EntryDLL": "OddCase.dll",
            "minimumApiVersion": "4.0.0",
            "updateKeys": ["Nexus:1"],
            "contentPackFor": { "uniqueID": "Test.Host", "minimumVersion": "2.0.0" },
            "dependencies": [
                { "UniqueId": "Test.Base", "isRequired": false, "Minimumversion": "3.0.0" }
            ]
        }
        """.utf8)))

        XCTAssertEqual(
            manifest,
            ModManifest(
                name: "Odd Case",
                version: "1.2.3",
                uniqueID: "Test.OddCase",
                entryDll: "OddCase.dll",
                minimumApiVersion: "4.0.0",
                updateKeys: ["Nexus:1"],
                contentPackFor: ModManifest.ContentPackFor(
                    uniqueID: "Test.Host",
                    minimumVersion: "2.0.0"
                ),
                dependencies: [
                    ModManifest.Dependency(
                        uniqueID: "Test.Base",
                        isRequired: false,
                        minimumVersion: "3.0.0"
                    )
                ]
            )
        )
    }

    func testScansManifestWithCommentsTrailingCommasAndByteOrderMark() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("LenientMod")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)

        let rawManifest = """
        {
            // SMAPI parses manifests leniently, so Seed Box must too.
            "Name": "Lenient Mod",
            "Author": "Test Author",
            "Version": "2.0.0",
            "Description": "Permissive JSON.",
            "UniqueID": "Test.LenientMod",
        }
        """
        var manifestData = Data([0xEF, 0xBB, 0xBF])
        manifestData.append(Data(rawManifest.utf8))
        try manifestData.write(to: modURL.appendingPathComponent("manifest.json"))

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first { $0.folderName == "LenientMod" }
        )

        XCTAssertEqual(mod.displayName, "Lenient Mod")
        XCTAssertEqual(mod.manifest?.version, "2.0.0")
        XCTAssertEqual(mod.manifest?.uniqueID, "Test.LenientMod")
    }

    func testPreviewImportRemovesExtractedArchivesWhenASourceFails() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("ExampleMod")
        let zipURL = downloadsURL.appendingPathComponent("ExampleMod.zip")
        let emptyFolderURL = downloadsURL.appendingPathComponent("NotAMod")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Example Mod", to: packageURL)
        try makeZip(from: packageURL, to: zipURL)
        try FileManager.default.createDirectory(at: emptyFolderURL, withIntermediateDirectories: true)

        let extractionDirectoriesBefore = extractedArchiveDirectoryNames()

        XCTAssertThrowsError(
            try ModLibrary.previewImport(from: [zipURL, emptyFolderURL], into: install)
        ) { error in
            XCTAssertEqual(error as? ModLibraryError, .noInstallableMods(emptyFolderURL))
        }

        XCTAssertEqual(extractedArchiveDirectoryNames(), extractionDirectoriesBefore)
    }

    func testScanFlagsSymlinkedFoldersAsInvalid() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let realModURL = install.modDirectoryURL.appendingPathComponent("RealMod")
        let linkTargetURL = temporaryDirectory.appendingPathComponent("Elsewhere")
        let linkURL = install.modDirectoryURL.appendingPathComponent("LinkedMod")

        try FileManager.default.createDirectory(at: realModURL, withIntermediateDirectories: true)
        try writeManifest(name: "Real Mod", to: realModURL)
        try FileManager.default.createDirectory(at: linkTargetURL, withIntermediateDirectories: true)
        try writeManifest(name: "Linked Mod", to: linkTargetURL)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: linkTargetURL)

        let scanResult = try ModLibrary.scanWithDiagnostics(install: install)

        XCTAssertEqual(scanResult.mods.map(\.displayName), ["Real Mod"])
        XCTAssertEqual(scanResult.invalidFolders.map(\.folderName), ["LinkedMod"])
    }

    func testRejectsArchiveExceedingEntryLimit() throws {
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("BigMod")
        let zipURL = downloadsURL.appendingPathComponent("BigMod.zip")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Big Mod", to: packageURL)
        for index in 1...3 {
            try "asset".write(
                to: packageURL.appendingPathComponent("asset\(index).txt"),
                atomically: true,
                encoding: .utf8
            )
        }
        try makeZip(from: packageURL, to: zipURL)

        let limits = ModArchiveExtractionLimits(
            maximumEntryCount: 2,
            maximumTotalUncompressedByteCount: .max
        )

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolve(
                from: zipURL,
                temporaryDirectory: temporaryDirectory,
                limits: limits
            )
        ) { error in
            XCTAssertEqual(
                error as? ModArchiveExtractionError,
                .tooManyEntries(zipURL, limit: 2)
            )
        }
    }

    func testRejectsArchiveExpandingBeyondSizeLimit() throws {
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("HugeMod")
        let zipURL = downloadsURL.appendingPathComponent("HugeMod.zip")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try String(repeating: "x", count: 4096).write(
            to: packageURL.appendingPathComponent("payload.txt"),
            atomically: true,
            encoding: .utf8
        )
        try makeZip(from: packageURL, to: zipURL)

        let limits = ModArchiveExtractionLimits(
            maximumEntryCount: .max,
            maximumTotalUncompressedByteCount: 1024
        )

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolve(
                from: zipURL,
                temporaryDirectory: temporaryDirectory,
                limits: limits
            )
        ) { error in
            XCTAssertEqual(
                error as? ModArchiveExtractionError,
                .expandsTooLarge(zipURL, limitByteCount: 1024)
            )
        }
    }

    func testRejectsLooseFolderContainingSymbolicLink() throws {
        let packageURL = temporaryDirectory.appendingPathComponent("LinkedMod")
        let outsideURL = temporaryDirectory.appendingPathComponent("Outside")
        let linkURL = packageURL.appendingPathComponent("LinkedAssets")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Linked Mod", to: packageURL)
        try FileManager.default.createDirectory(at: outsideURL, withIntermediateDirectories: true)
        try "private".write(
            to: outsideURL.appendingPathComponent("outside.txt"),
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.createSymbolicLink(
            at: linkURL,
            withDestinationURL: outsideURL
        )

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolve(
                from: packageURL,
                temporaryDirectory: temporaryDirectory
            )
        ) { error in
            guard case .symbolicLinkNotAllowed(let rejectedURL) =
                    error as? ModArchiveExtractionError
            else {
                return XCTFail("Expected symbolicLinkNotAllowed, got \(error).")
            }
            XCTAssertEqual(rejectedURL.lastPathComponent, linkURL.lastPathComponent)
        }
    }

    func testRejectsArchiveContainingSymbolicLinkBeforeExtraction() throws {
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let packageURL = downloadsURL.appendingPathComponent("LinkedArchive")
        let outsideURL = temporaryDirectory.appendingPathComponent("Outside")
        let linkURL = packageURL.appendingPathComponent("LinkedAssets")
        let zipURL = downloadsURL.appendingPathComponent("LinkedArchive.zip")

        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Linked Archive", to: packageURL)
        try FileManager.default.createDirectory(at: outsideURL, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: linkURL,
            withDestinationURL: outsideURL
        )
        try makeZip(from: packageURL, to: zipURL)
        let extractionDirectoriesBefore = extractedArchiveDirectoryNames()

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolve(
                from: zipURL,
                temporaryDirectory: temporaryDirectory
            )
        ) { error in
            guard case .symbolicLinkNotAllowed(let rejectedURL) =
                    error as? ModArchiveExtractionError
            else {
                return XCTFail("Expected symbolicLinkNotAllowed, got \(error).")
            }
            XCTAssertEqual(rejectedURL.lastPathComponent, linkURL.lastPathComponent)
        }
        XCTAssertEqual(extractedArchiveDirectoryNames(), extractionDirectoriesBefore)
    }

    func testAppliesResourceLimitsToLooseFolders() throws {
        let packageURL = temporaryDirectory.appendingPathComponent("LargeFolderMod")
        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try writeManifest(name: "Large Folder Mod", to: packageURL)
        try "asset".write(
            to: packageURL.appendingPathComponent("asset.txt"),
            atomically: true,
            encoding: .utf8
        )
        let limits = ModArchiveExtractionLimits(
            maximumEntryCount: 1,
            maximumTotalUncompressedByteCount: .max
        )

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolve(
                from: packageURL,
                temporaryDirectory: temporaryDirectory,
                limits: limits
            )
        ) { error in
            XCTAssertEqual(
                error as? ModArchiveExtractionError,
                .tooManyEntries(packageURL, limit: 1)
            )
        }
    }

    func testSelectionLimitCleansAlreadyExtractedArchives() throws {
        let downloadsURL = temporaryDirectory.appendingPathComponent("Downloads")
        let firstPackageURL = downloadsURL.appendingPathComponent("FirstMod")
        let secondPackageURL = downloadsURL.appendingPathComponent("SecondMod")
        let firstZipURL = downloadsURL.appendingPathComponent("FirstMod.zip")
        let secondZipURL = downloadsURL.appendingPathComponent("SecondMod.zip")

        try FileManager.default.createDirectory(
            at: firstPackageURL,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: secondPackageURL,
            withIntermediateDirectories: true
        )
        try writeManifest(name: "First Mod", to: firstPackageURL)
        try writeManifest(name: "Second Mod", to: secondPackageURL)
        try makeZip(from: firstPackageURL, to: firstZipURL)
        try makeZip(from: secondPackageURL, to: secondZipURL)

        let extractionDirectoriesBefore = extractedArchiveDirectoryNames()
        let selectionLimits = ModImportSelectionLimits(
            maximumSourceCount: 2,
            maximumEntryCount: 1,
            maximumTotalByteCount: .max
        )

        XCTAssertThrowsError(
            try ModInstallSourceResolver.resolveAll(
                from: [firstZipURL, secondZipURL],
                temporaryDirectory: temporaryDirectory,
                selectionLimits: selectionLimits
            )
        ) { error in
            XCTAssertEqual(
                error as? ModArchiveExtractionError,
                .selectionHasTooManyEntries(limit: 1)
            )
        }
        XCTAssertEqual(extractedArchiveDirectoryNames(), extractionDirectoriesBefore)
    }

    func testAbandonedExtractionCleanupRequiresSeedBoxMarker() throws {
        let markedURL = temporaryDirectory.appendingPathComponent(
            "\(ModImportSecurity.extractionDirectoryPrefix)marked",
            isDirectory: true
        )
        let unmarkedURL = temporaryDirectory.appendingPathComponent(
            "\(ModImportSecurity.extractionDirectoryPrefix)unmarked",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: markedURL, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: unmarkedURL, withIntermediateDirectories: false)
        try Data().write(
            to: markedURL.appendingPathComponent(
                ModImportSecurity.extractionMarkerFileName
            )
        )
        let oldDate = Date().addingTimeInterval(
            -(ModImportSecurity.abandonedExtractionAge + 60)
        )
        try FileManager.default.setAttributes(
            [.modificationDate: oldDate],
            ofItemAtPath: markedURL.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: oldDate],
            ofItemAtPath: unmarkedURL.path
        )

        ModImportSecurity.removeAbandonedExtractionDirectories(in: temporaryDirectory)

        XCTAssertFalse(FileManager.default.fileExists(atPath: markedURL.path))
        XCTAssertTrue(FileManager.default.directoryExists(at: unmarkedURL))
    }

    func testImportsUnpackAndCleanUpOnlyInTheirOwnTemporaryDirectory() throws {
        let packageURL = try makeModPackage(name: "Example Mod", in: makeDownloadsDirectory())
        let zipURL = temporaryDirectory.appendingPathComponent("ExampleMod.zip")
        try makeZip(from: packageURL, to: zipURL)
        let imports: [(String, (StardewInstall) throws -> Void)] = [
            ("preview", { install in
                let preview = try ModLibrary.previewImport(from: [zipURL], into: install)
                let extractions = preview.temporaryExtractionDirectories
                XCTAssertEqual(extractions.count, 1)
                for extraction in extractions {
                    self.assertIsInside(extraction, install.temporaryDirectory)
                }
                ModLibrary.discardImportPreview(preview)
            }),
            ("install", { install in
                let result = try ModLibrary.installMods(from: [zipURL], into: install)
                XCTAssertEqual(result.installed.map(\.displayName), ["Example Mod"])
            })
        ]

        for (name, runImport) in imports {
            let own = try makeAbandonedExtraction(inRootNamed: "Own \(name)")
            let other = try makeAbandonedExtraction(inRootNamed: "Other \(name)")
            var install = try makeInstall()
            install.temporaryDirectory = own.root

            try runImport(install)

            XCTAssertEqual(
                try FileManager.default.contentsOfDirectory(atPath: own.root.path),
                [],
                name
            )
            XCTAssertTrue(FileManager.default.directoryExists(at: other.abandoned), name)
        }
    }

    func testManifestCacheReflectsOnDiskChanges() throws {
        let modURL = temporaryDirectory.appendingPathComponent("CachedMod", isDirectory: true)
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        let manifestURL = modURL.appendingPathComponent("manifest.json")

        try writeManifest(name: "Cached Mod", to: modURL, version: "1.0.0")
        XCTAssertEqual(ModManifestReader.loadManifest(at: manifestURL)?.version, "1.0.0")
        XCTAssertEqual(ModManifestReader.loadManifest(at: manifestURL)?.version, "1.0.0")

        try writeManifest(
            name: "Cached Mod With A Longer Name",
            to: modURL,
            version: "2.0.0"
        )

        XCTAssertEqual(ModManifestReader.loadManifest(at: manifestURL)?.version, "2.0.0")
    }

    func testIgnoresImplausiblyLargeManifest() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let modURL = install.modDirectoryURL.appendingPathComponent("OversizedManifestMod")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)

        let padding = String(repeating: "x", count: ModManifestReader.maximumManifestByteCount)
        let oversizedManifest = """
        {"Name": "Oversized Mod", "Version": "1.0.0", "Description": "\(padding)"}
        """
        try oversizedManifest.write(
            to: modURL.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )

        let mod = try XCTUnwrap(
            ModLibrary.scan(install: install).first { $0.folderName == "OversizedManifestMod" }
        )

        XCTAssertNil(mod.manifest)
        XCTAssertEqual(mod.displayName, "OversizedManifestMod")
    }

    func testManifestSearchDoesNotFollowSymbolicLinks() throws {
        let modURL = temporaryDirectory.appendingPathComponent(
            "LinkedManifestMod",
            isDirectory: true
        )
        let outsideDirectory = temporaryDirectory.appendingPathComponent(
            "Outside",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: modURL,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: outsideDirectory,
            withIntermediateDirectories: true
        )
        try writeManifest(name: "Outside Mod", to: outsideDirectory)

        let linkedManifest = modURL.appendingPathComponent("manifest.json")
        try FileManager.default.createSymbolicLink(
            at: linkedManifest,
            withDestinationURL: outsideDirectory.appendingPathComponent(
                "manifest.json"
            )
        )
        let linkedDirectory = modURL.appendingPathComponent(
            "Nested",
            isDirectory: true
        )
        try FileManager.default.createSymbolicLink(
            at: linkedDirectory,
            withDestinationURL: outsideDirectory
        )

        XCTAssertNil(ModManifestReader.loadManifest(at: linkedManifest))
        XCTAssertNil(ModManifestReader.findManifest(in: modURL))
    }

    func testUpdatingModPreservesUserConfig() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")
        let userConfig = #"{"difficulty": "hard"}"#
        try userConfig.write(
            to: installedURL.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        let updated = try XCTUnwrap(result.updated.first)
        XCTAssertTrue(updated.preservedConfig)
        XCTAssertEqual(
            try String(contentsOf: installedURL.appendingPathComponent("config.json"), encoding: .utf8),
            userConfig
        )
        XCTAssertEqual(
            ModManifestReader.loadManifest(at: installedURL.appendingPathComponent("manifest.json"))?.version,
            "2.0.0"
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: updated.archivedURL.appendingPathComponent("config.json").path
            ),
            "The archived copy keeps the original config too."
        )
    }

    func testUserConfigWinsOverShippedDefaultConfig() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")
        let userConfig = #"{"difficulty": "hard"}"#
        try userConfig.write(
            to: installedURL.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")
        try #"{"difficulty": "default"}"#.write(
            to: newVersionURL.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        XCTAssertEqual(result.updated.first?.preservedConfig, true)
        XCTAssertEqual(
            try String(contentsOf: installedURL.appendingPathComponent("config.json"), encoding: .utf8),
            userConfig
        )
    }

    func testSymlinkedUserConfigIsNotCarriedIntoUpdate() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")

        let outsideConfigURL = temporaryDirectory.appendingPathComponent("Outside Config.json")
        let outsideConfig = #"{"difficulty": "outside"}"#
        try outsideConfig.write(to: outsideConfigURL, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: installedURL.appendingPathComponent("config.json"),
            withDestinationURL: outsideConfigURL
        )

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")
        let shippedConfig = #"{"difficulty": "default"}"#
        try shippedConfig.write(
            to: newVersionURL.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        let updated = try XCTUnwrap(result.updated.first)
        XCTAssertFalse(updated.preservedConfig)
        XCTAssertTrue(updated.settingsPreservationFailed)
        XCTAssertEqual(
            try String(contentsOf: installedURL.appendingPathComponent("config.json"), encoding: .utf8),
            shippedConfig
        )
        XCTAssertEqual(
            try String(contentsOf: outsideConfigURL, encoding: .utf8),
            outsideConfig
        )
        XCTAssertNotEqual(
            try installedURL.appendingPathComponent("config.json")
                .resourceValues(forKeys: [.isSymbolicLinkKey])
                .isSymbolicLink,
            true
        )
    }

    func testUpdateWithoutExistingConfigPreservesNothing() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        XCTAssertEqual(result.updated.first?.preservedConfig, false)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: installedURL.appendingPathComponent("config.json").path
            )
        )
    }

    func testFailedConfigCarryIsReportedNotSilent() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")
        let configURL = installedURL.appendingPathComponent("config.json")
        try #"{"difficulty": "hard"}"#.write(to: configURL, atomically: true, encoding: .utf8)
        // An unreadable config makes the carry-forward copy fail.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: configURL.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: configURL.path)
        }

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        let updated = try XCTUnwrap(result.updated.first)
        XCTAssertFalse(updated.preservedConfig)
        XCTAssertTrue(updated.settingsPreservationFailed)
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: updated.archivedURL.appendingPathComponent("config.json").path
        )
    }

    func testShippedConfigSurvivesFailedCarryForward() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "1.0.0", uniqueID: "Test.Alpha")
        let configURL = installedURL.appendingPathComponent("config.json")
        try #"{"difficulty": "hard"}"#.write(to: configURL, atomically: true, encoding: .utf8)
        // An unreadable old config makes the carry-forward fail.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: configURL.path)

        let newVersionURL = temporaryDirectory.appendingPathComponent("Downloads").appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: newVersionURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: newVersionURL, version: "2.0.0", uniqueID: "Test.Alpha")
        let shippedConfig = #"{"difficulty": "default"}"#
        try shippedConfig.write(
            to: newVersionURL.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )

        let result = try ModLibrary.installMods(from: [newVersionURL], into: install)

        let updated = try XCTUnwrap(result.updated.first)
        XCTAssertTrue(updated.settingsPreservationFailed)
        XCTAssertEqual(
            try String(contentsOf: installedURL.appendingPathComponent("config.json"), encoding: .utf8),
            shippedConfig,
            "A failed carry-forward must not destroy the new version's shipped config."
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: installedURL.appendingPathComponent(".seedbox-config-staging").path
            ),
            "Staging leftovers must be cleaned up."
        )
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: updated.archivedURL.appendingPathComponent("config.json").path
        )
    }

    func testAbandonedInstallCleanupDoesNotFollowSymbolicLinks() throws {
        let modsDirectory = try makeModsDirectory()
        let outsideDirectory = temporaryDirectory.appendingPathComponent(
            "Outside Staging Target",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: outsideDirectory,
            withIntermediateDirectories: true
        )
        let sentinelURL = outsideDirectory.appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to: sentinelURL)
        let linkedStagingURL = modsDirectory.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)\(UUID().uuidString)"
        )
        let unmarkedStagingURL = modsDirectory.appendingPathComponent(
            "\(ModInstallWorkflow.installStagingDirectoryPrefix)\(UUID().uuidString)"
        )
        try FileManager.default.createSymbolicLink(
            at: linkedStagingURL,
            withDestinationURL: outsideDirectory
        )
        try FileManager.default.createDirectory(
            at: unmarkedStagingURL,
            withIntermediateDirectories: false
        )

        try ModInstallWorkflow.removeAbandonedStagingDirectories(
            in: modsDirectory,
            fileManager: .default
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: linkedStagingURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unmarkedStagingURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinelURL.path))
    }

    func testArchiveSummaryCacheInvalidatesWhenArchiveChanges() throws {
        let modsDirectory = try makeModsDirectory()
        let archiveDirectory = temporaryDirectory.appendingPathComponent("Archived Mods")
        let install = StardewInstall(
            modsDirectory: modsDirectory,
            modSetDirectory: temporaryDirectory.appendingPathComponent("Mod Sets", isDirectory: true),
            temporaryDirectory: temporaryDirectory
        )

        let firstModURL = modsDirectory.appendingPathComponent("FirstMod")
        try FileManager.default.createDirectory(at: firstModURL, withIntermediateDirectories: true)
        try writeManifest(name: "First Mod", to: firstModURL)
        _ = try ModArchive.archive(
            firstModURL,
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .deleted
        )

        let firstSummary = try ModArchive.summary(in: archiveDirectory)
        XCTAssertEqual(firstSummary.archivedModCount, 1)
        XCTAssertEqual(try ModArchive.summary(in: archiveDirectory), firstSummary)

        let secondModURL = modsDirectory.appendingPathComponent("SecondMod")
        try FileManager.default.createDirectory(at: secondModURL, withIntermediateDirectories: true)
        try writeManifest(name: "Second Mod", to: secondModURL)
        _ = try ModArchive.archive(
            secondModURL,
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .deleted
        )

        let secondSummary = try ModArchive.summary(in: archiveDirectory)
        XCTAssertEqual(secondSummary.archivedModCount, 2)
        XCTAssertGreaterThan(secondSummary.totalByteCount, firstSummary.totalByteCount)
    }

    func testPreviewRejectsConflictingFileAtDestinationLikeInstallDoes() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let sourceURL = temporaryDirectory.appendingPathComponent("ConflictMod")
        try FileManager.default.createDirectory(at: sourceURL, withIntermediateDirectories: true)
        try writeManifest(name: "Conflict Mod", to: sourceURL)

        let conflictingFileURL = install.modDirectoryURL.appendingPathComponent("ConflictMod")
        try "not a folder".write(to: conflictingFileURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(
            try ModLibrary.previewImport(from: [sourceURL], into: install)
        ) { error in
            XCTAssertEqual(error as? ModLibraryError, .destinationExists(conflictingFileURL))
        }
        XCTAssertThrowsError(
            try ModLibrary.installMods(from: [sourceURL], into: install)
        ) { error in
            XCTAssertEqual(error as? ModLibraryError, .destinationExists(conflictingFileURL))
        }
    }

    func testPreviewAndInstallAgreeOnDuplicateOfSkippedInstalledMod() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)
        let installedURL = install.modDirectoryURL.appendingPathComponent("Alpha")
        try FileManager.default.createDirectory(at: installedURL, withIntermediateDirectories: true)
        try writeManifest(name: "Alpha", to: installedURL, version: "2.0.0", uniqueID: "Test.Alpha")

        let firstCopyURL = temporaryDirectory.appendingPathComponent("Copy1").appendingPathComponent("Alpha")
        let secondCopyURL = temporaryDirectory.appendingPathComponent("Copy2").appendingPathComponent("Alpha")
        for copyURL in [firstCopyURL, secondCopyURL] {
            try FileManager.default.createDirectory(at: copyURL, withIntermediateDirectories: true)
            try writeManifest(name: "Alpha", to: copyURL, version: "1.0.0", uniqueID: "Test.Alpha")
        }

        let preview = try ModLibrary.previewImport(
            from: [firstCopyURL, secondCopyURL],
            into: install
        )
        XCTAssertEqual(preview.items.map(\.action), [.downgrade, .duplicateInSelection])

        let installResult = try ModLibrary.installMods(
            from: [firstCopyURL, secondCopyURL],
            into: install,
            replacementPolicy: .newerOnly
        )
        XCTAssertTrue(installResult.installed.isEmpty)
        XCTAssertTrue(installResult.updated.isEmpty)
        XCTAssertEqual(
            installResult.skipped.map(\.reason),
            [.alreadyInstalled, .duplicateInSelection]
        )
    }

    func testArchiveSidecarPreservesExactDateAndReason() throws {
        let modsDirectory = try makeModsDirectory()
        let archiveDirectory = temporaryDirectory.appendingPathComponent("Archived Mods")
        let install = StardewInstall(
            modsDirectory: modsDirectory,
            modSetDirectory: temporaryDirectory.appendingPathComponent("Mod Sets", isDirectory: true),
            temporaryDirectory: temporaryDirectory
        )
        let modURL = modsDirectory.appendingPathComponent("ArchivedMod")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Archived Mod", to: modURL)

        let archiveDate = Date(timeIntervalSince1970: 1_750_000_000.25)
        let archivedURL = try ModArchive.archive(
            modURL,
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .updated,
            date: archiveDate
        )

        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: archiveDirectory).first)
        XCTAssertEqual(archivedMod.reason, .updated)
        XCTAssertEqual(
            archivedMod.archivedDate?.timeIntervalSince1970 ?? 0,
            archiveDate.timeIntervalSince1970,
            accuracy: 0.001
        )

        try FileManager.default.removeItem(
            at: archivedURL
                .deletingLastPathComponent()
                .appendingPathComponent(ModArchive.containerInfoFileName)
        )
        let fallbackArchivedMod = try XCTUnwrap(
            ModArchive.archivedMods(in: archiveDirectory).first
        )
        XCTAssertEqual(fallbackArchivedMod.reason, .updated)
        XCTAssertEqual(
            fallbackArchivedMod.archivedDate?.timeIntervalSince1970 ?? 0,
            archiveDate.timeIntervalSince1970,
            accuracy: 1
        )
    }

    func testArchivingRefusesSymbolicLinkArchiveDirectory() throws {
        let install = try makeInstall()
        let modURL = install.modDirectoryURL.appendingPathComponent("ArchivedMod")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Archived Mod", to: modURL)

        let outsideDirectory = temporaryDirectory.appendingPathComponent(
            "Outside Archive",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: outsideDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: install.archivedModsDirectoryURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: install.archivedModsDirectoryURL,
            withDestinationURL: outsideDirectory
        )

        XCTAssertThrowsError(
            try ModArchive.archive(
                modURL,
                into: install,
                reason: .deleted
            )
        ) { error in
            XCTAssertEqual(
                error as? FileMoveTransactionSecurityError,
                .symbolicLinkEndpoint
            )
        }
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
        XCTAssertTrue(
            try FileManager.default.contentsOfDirectory(atPath: outsideDirectory.path).isEmpty
        )
    }

    func testArchiveBrowserIgnoresSymbolicLinkContainers() throws {
        let archiveDirectory = temporaryDirectory.appendingPathComponent(
            "Archived Mods",
            isDirectory: true
        )
        let outsideContainer = temporaryDirectory.appendingPathComponent(
            "Outside Container",
            isDirectory: true
        )
        let outsideMod = outsideContainer.appendingPathComponent(
            "Outside Mod",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: archiveDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: outsideMod,
            withIntermediateDirectories: true
        )
        try writeManifest(name: "Outside Mod", to: outsideMod)
        try FileManager.default.createSymbolicLink(
            at: archiveDirectory.appendingPathComponent("Linked Container"),
            withDestinationURL: outsideContainer
        )

        XCTAssertTrue(
            try ModArchive.archivedMods(in: archiveDirectory).isEmpty
        )
        XCTAssertTrue(FileManager.default.directoryExists(at: outsideMod))
    }

    func testLegacyArchiveContainerWithoutSidecarStillParses() throws {
        let archiveDirectory = temporaryDirectory.appendingPathComponent("Archived Mods")
        let containerURL = archiveDirectory.appendingPathComponent(
            "2026-01-02T03-04-05Z-deleted",
            isDirectory: true
        )
        let archivedModURL = containerURL.appendingPathComponent("OldMod")
        try FileManager.default.createDirectory(at: archivedModURL, withIntermediateDirectories: true)
        try writeManifest(name: "Old Mod", to: archivedModURL)

        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: archiveDirectory).first)

        XCTAssertEqual(archivedMod.reason, .deleted)
        XCTAssertEqual(
            archivedMod.archivedDate,
            ISO8601DateFormatter().date(from: "2026-01-02T03:04:05Z")
        )
    }

    func testRestoringLastArchivedModRemovesContainerDespiteSidecar() throws {
        let install = try makeInstall()
        let archiveDirectory = install.archivedModsDirectoryURL
        let modURL = install.modDirectoryURL.appendingPathComponent("RestorableMod")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Restorable Mod", to: modURL)

        _ = try ModArchive.archive(
            modURL,
            into: install,
            archiveDirectory: archiveDirectory,
            reason: .deleted
        )
        let archivedMod = try XCTUnwrap(ModArchive.archivedMods(in: archiveDirectory).first)

        _ = try ModLibrary.restoreArchivedMods(
            [archivedMod],
            into: install,
            archiveDirectory: archiveDirectory
        )

        XCTAssertFalse(
            FileManager.default.fileExists(atPath: archivedMod.containerURL.path),
            "Container holding only the metadata sidecar should be removed."
        )
        XCTAssertTrue(FileManager.default.directoryExists(at: modURL))
    }

    private func extractedArchiveDirectoryNames() -> Set<String> {
        let children = (try? FileManager.default.contentsOfDirectory(
            atPath: temporaryDirectory.path
        )) ?? []
        return Set(
            children.filter {
                $0.hasPrefix(ModImportSecurity.extractionDirectoryPrefix)
            }
        )
    }

    private func makeAbandonedExtraction(
        inRootNamed name: String
    ) throws -> (root: URL, abandoned: URL) {
        try makeTemporaryRoot(
            named: name,
            abandonedPrefix: ModImportSecurity.extractionDirectoryPrefix,
            markerFileName: ModImportSecurity.extractionMarkerFileName,
            age: ModImportSecurity.abandonedExtractionAge + 60
        )
    }

    private func makeZip(from sourceURL: URL, to zipURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = [
            "-c",
            "-k",
            "--sequesterRsrc",
            sourceURL.path,
            zipURL.path
        ]
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "SeedBoxTests",
                code: Int(process.terminationStatus),
                userInfo: [
                    NSLocalizedDescriptionKey: "ditto failed to create \(zipURL.path)."
                ]
            )
        }
    }
}
