import XCTest
@testable import SeedBox

final class StardewInstallTests: SeedBoxTestCase {
    func testDefaultSteamPathUsesModsDirectoryInsideStardewBundle() {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)

        XCTAssertEqual(
            StardewInstall.defaultModsDirectory(
                homeDirectory: home,
                applicationsDirectory: temporaryDirectory
                    .appendingPathComponent("Applications", isDirectory: true)
            )
            .path,
            home.path
                + "/Library/Application Support/Steam/steamapps/common/Stardew Valley/Contents/MacOS/Mods"
        )
    }

    func testUserHomeDirectoryIsNotTheAppContainer() {
        let homePath = AppFolders.userHomeDirectory.path

        XCTAssertTrue(homePath.hasPrefix("/"))
        XCTAssertFalse(homePath.contains("/Library/Containers/"), homePath)
        XCTAssertEqual(AppFolders.live.homeDirectory, AppFolders.userHomeDirectory)
    }

    func testHomeDirectoryComesFromTheAccountRecord() {
        var account = passwd()

        "/Volumes/Homes/example".withCString { path in
            account.pw_dir = UnsafeMutablePointer(mutating: path)
            XCTAssertEqual(AppFolders.homeDirectory(of: &account).path, "/Volumes/Homes/example")
        }
    }

    func testHomeDirectoryWithoutAUsableAccountRecordIsTheUsersFolder() {
        XCTAssertEqual(AppFolders.homeDirectory(of: nil).path, "/Users")

        var account = passwd()
        XCTAssertEqual(AppFolders.homeDirectory(of: &account).path, "/Users")

        for path in ["", "relative/path"] {
            path.withCString { path in
                account.pw_dir = UnsafeMutablePointer(mutating: path)
                XCTAssertEqual(AppFolders.homeDirectory(of: &account).path, "/Users")
            }
        }
    }

    func testDefaultModSetDirectoryUsesApplicationSupport() {
        let applicationSupportDirectory = URL(
            fileURLWithPath: "/Users/example/Library/Application Support",
            isDirectory: true
        )

        XCTAssertEqual(
            StardewInstall.defaultModSetDirectory(
                applicationSupportDirectory: applicationSupportDirectory
            )
            .path,
            "/Users/example/Library/Application Support/Seed Box/Mod Sets"
        )
    }

    func testDefaultAuditLogUsesApplicationSupport() {
        let applicationSupportDirectory = URL(
            fileURLWithPath: "/Users/example/Library/Application Support",
            isDirectory: true
        )

        XCTAssertEqual(
            StardewInstall.defaultAuditLogURL(
                applicationSupportDirectory: applicationSupportDirectory
            )
            .path,
            "/Users/example/Library/Application Support/Seed Box/Audit Log.plist"
        )
    }

    func testDefaultSmartModSetStoreUsesApplicationSupport() {
        let applicationSupportDirectory = URL(
            fileURLWithPath: "/Users/example/Library/Application Support",
            isDirectory: true
        )

        XCTAssertEqual(
            StardewInstall.defaultSmartModSetStoreURL(
                applicationSupportDirectory: applicationSupportDirectory
            )
            .path,
            "/Users/example/Library/Application Support/Seed Box/Smart Mod Sets.plist"
        )
    }

    func testDefaultPathFallsBackToGOGWhenSteamMacOSIsMissing() throws {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)
        let applicationsDirectory = temporaryDirectory.appendingPathComponent("Applications", isDirectory: true)
        let gogMacOSDirectory = applicationsDirectory
            .appendingPathComponent("Stardew Valley.app")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")

        try FileManager.default.createDirectory(
            at: gogMacOSDirectory,
            withIntermediateDirectories: true
        )

        let defaultPath = StardewInstall.defaultModsDirectory(
            homeDirectory: home,
            applicationsDirectory: applicationsDirectory
        )

        XCTAssertEqual(
            defaultPath.path,
            gogMacOSDirectory.appendingPathComponent("Mods").path
        )
    }

    func testKnownDefaultModsDirectoryDetectionIsFalseWhenNeitherExists() {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)
        let applicationsDirectory = temporaryDirectory.appendingPathComponent("Applications", isDirectory: true)

        XCTAssertFalse(
            StardewInstall.hasAnyKnownDefaultModsDirectory(
                homeDirectory: home,
                applicationsDirectory: applicationsDirectory
            )
        )
    }

    func testKnownDefaultModsDirectoryDetectionFindsSteamMods() throws {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)
        let applicationsDirectory = temporaryDirectory.appendingPathComponent("Applications", isDirectory: true)
        let steamModsDirectory = home
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("Steam")
            .appendingPathComponent("steamapps")
            .appendingPathComponent("common")
            .appendingPathComponent("Stardew Valley")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")
            .appendingPathComponent("Mods")

        try FileManager.default.createDirectory(
            at: steamModsDirectory,
            withIntermediateDirectories: true
        )

        XCTAssertTrue(
            StardewInstall.hasAnyKnownDefaultModsDirectory(
                homeDirectory: home,
                applicationsDirectory: applicationsDirectory
            )
        )
    }

    func testKnownDefaultModsDirectoryDetectionFindsGOGMods() throws {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)
        let applicationsDirectory = temporaryDirectory.appendingPathComponent("Applications", isDirectory: true)
        let gogModsDirectory = applicationsDirectory
            .appendingPathComponent("Stardew Valley.app")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")
            .appendingPathComponent("Mods")

        try FileManager.default.createDirectory(
            at: gogModsDirectory,
            withIntermediateDirectories: true
        )

        XCTAssertTrue(
            StardewInstall.hasAnyKnownDefaultModsDirectory(
                homeDirectory: home,
                applicationsDirectory: applicationsDirectory
            )
        )
    }

    func testDefaultPathPrefersSteamWhenBothSteamAndGOGExist() throws {
        let home = temporaryDirectory.appendingPathComponent("Home", isDirectory: true)
        let applicationsDirectory = temporaryDirectory.appendingPathComponent("Applications", isDirectory: true)
        let steamMacOSDirectory = home
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("Steam")
            .appendingPathComponent("steamapps")
            .appendingPathComponent("common")
            .appendingPathComponent("Stardew Valley")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")
        let gogMacOSDirectory = applicationsDirectory
            .appendingPathComponent("Stardew Valley.app")
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")

        try FileManager.default.createDirectory(
            at: steamMacOSDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: gogMacOSDirectory,
            withIntermediateDirectories: true
        )

        let defaultPath = StardewInstall.defaultModsDirectory(
            homeDirectory: home,
            applicationsDirectory: applicationsDirectory
        )

        XCTAssertEqual(
            defaultPath.path,
            steamMacOSDirectory.appendingPathComponent("Mods").path
        )
    }

    func testInstallStatusCanManageModsWhenModsFolderExists() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)

        XCTAssertTrue(install.status().canManageMods)
    }

    func testInstallUsesProvidedModsFolder() throws {
        let modsDirectory = try makeModsDirectory()
        let install = makeInstall(modsDirectory: modsDirectory)

        XCTAssertEqual(install.modDirectoryURL.lastPathComponent, "Mods")
        XCTAssertEqual(install.modDirectoryURL.standardizedFileURL.path, modsDirectory.standardizedFileURL.path)
    }
}
