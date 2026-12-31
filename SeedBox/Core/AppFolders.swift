import Foundation

/// The folders Seed Box uses besides the chosen Mods folder. Nothing here has a
/// default: the app asks for ``live``, and each test names folders of its own.
struct AppFolders: Sendable {
    /// Searched for the Steam copy of the game.
    var homeDirectory: URL
    /// Searched for the GOG copy of the game.
    var applicationsDirectory: URL
    var modSetDirectory: URL
    /// Where imports and exports are prepared, and where abandoned ones are
    /// deleted.
    var temporaryDirectory: URL

    /// The user's own home folder. In the sandbox, `FileManager` answers with
    /// the app's container instead.
    static var userHomeDirectory: URL {
        homeDirectory(of: getpwuid(getuid()))
    }

    /// The home folder in an account record, or the folder that holds everyone's
    /// if macOS has no record or the record names none. It only says where to look
    /// for the game and where a folder picker opens.
    static func homeDirectory(of account: UnsafePointer<passwd>?) -> URL {
        if let directory = account?.pointee.pw_dir {
            let path = String(cString: directory)
            if path.hasPrefix("/") {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return URL(fileURLWithPath: "/Users", isDirectory: true)
    }

    /// The user's own folders.
    static var live: AppFolders {
        AppFolders(
            homeDirectory: userHomeDirectory,
            applicationsDirectory: URL(fileURLWithPath: "/Applications", isDirectory: true),
            modSetDirectory: StardewInstall.defaultModSetDirectory(),
            temporaryDirectory: FileManager.default.temporaryDirectory
        )
    }

    /// Looks for the game on disk, so ask only when no Mods folder is saved.
    func defaultModsDirectory() -> URL {
        StardewInstall.defaultModsDirectory(
            homeDirectory: homeDirectory,
            applicationsDirectory: applicationsDirectory
        )
    }

    func install(modsDirectoryPath: String) -> StardewInstall {
        StardewInstall(
            modsDirectory: URL(fileURLWithPath: modsDirectoryPath, isDirectory: true),
            modSetDirectory: modSetDirectory,
            temporaryDirectory: temporaryDirectory
        )
    }
}
