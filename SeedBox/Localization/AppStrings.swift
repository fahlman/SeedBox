import Foundation

enum AppStrings {
    enum App {
        static let name = String(localized: "Seed Box")
        static let unknownBuild = String(localized: "Unknown Build")
        static let unknownVersion = String(localized: "Unknown Version")

        static func versionBuild(version: String, build: String) -> String {
            String(localized: "Version \(version) (Build \(build))")
        }
    }

    enum ModSetNames {
        static let all = String(localized: "All")
        static let defaultSet = String(localized: "Default")
        static let none = String(localized: "None")
        static let current = String(localized: "Current")
        static let newSet = String(localized: "New Set")
        static let untitledSet = String(localized: "Untitled Set")

        static func copiedSetName(_ setName: String) -> String {
            String(localized: "\(setName) Copy")
        }
    }

    enum Setup {
        static let chooseFolder = String(localized: "Choose Folder")
        static let chooseModsFolderTitle = String(localized: "Choose Mods Folder")
        static let createFolder = String(localized: "Create Folder")
        static let needsAccess = String(localized: "Needs access")
        static let missing = String(localized: "Missing")
        static let ready = String(localized: "Ready")
        static let seedBoxManagesModsFolder = String(localized: "Seed Box manages this Mods folder directly.")
        static let selectModsFolder = String(localized: "Select the Mods folder Seed Box should manage.")

        static func createFolderTitle(_ folderName: String) -> String {
            String(localized: "Create \(folderName)")
        }

        static func folderIsReady(_ folderName: String) -> String {
            String(localized: "\(folderName) is ready.")
        }
    }

    enum EmptyState {
        static let addModsPrompt = String(localized: "Add a mod folder or ZIP archive to install it.")

        static func noMods(in folderName: String) -> String {
            String(localized: "No mods in \(folderName)")
        }
    }

    enum ModSetEditor {
        static let createAction = String(localized: "Create")
        static let createTitle = String(localized: "New Mod Set")
        static let duplicateAction = String(localized: "Duplicate")
        static let duplicateTitle = String(localized: "Duplicate Mod Set")
        static let editAction = String(localized: "Save")
        static let editTitle = String(localized: "Edit Mod Set")
        static let baseSet = String(localized: "Base Set")
        static let noBaseSet = String(localized: "No Base Set")
    }

    enum Search {
        static let prompt = String(localized: "Search Mods")
    }

    enum Library {
        static let allMods = String(localized: "All Mods")
        static let contentPatcherMods = String(localized: "Content Patcher Mods")
        static let disabled = String(localized: "Library.disabled", defaultValue: "Disabled")
        static let enabled = String(localized: "Library.enabled", defaultValue: "Enabled")
        static let errors = String(localized: "Errors")
        static let library = String(localized: "Library")
        static let noMatchingMods = String(localized: "No Matching Mods")
        static let noRecentlyDeletedMods = String(localized: "No Recently Deleted Mods")
        static let recentlyAdded = String(localized: "Recently Added")
        static let recentlyDeleted = String(localized: "Recently Deleted")
        static let recentlyUpdated = String(localized: "Recently Updated")
        static let savedSearches = String(localized: "Saved Searches")
        static let smapiMods = String(localized: "SMAPI Mods")
        static let updatesAvailable = String(localized: "Updates Available")
        static let warnings = String(localized: "Warnings")

        static func pressSpaceToApply(_ setName: String) -> String {
            String(localized: "Press Space to apply \(setName).")
        }

        static func inheritsFrom(_ baseSetName: String) -> String {
            String(localized: "Inherits from \(baseSetName)")
        }
    }

    enum Common {
        static let cancel = String(localized: "Cancel")
        static let delete = String(localized: "Delete")
        static let ok = String(localized: "OK")
    }

    enum Commands {
        static let aboutSeedBox = String(localized: "About Seed Box")
        static let addMods = String(localized: "Add Mods...")
        static let checkForUpdates = String(localized: "Check for Updates…")
        static let chooseModsFolder = String(localized: "Choose Mods Folder...")
        static let compareModSet = String(localized: "Compare Mod Set")
        static let deleteModSet = String(localized: "Delete Mod Set")
        static let deleteSelectedMod = String(localized: "Delete Selected Mod")
        static let disableSelectedMods = String(localized: "Disable Selected Mods")
        static let duplicateModSet = String(localized: "Duplicate Mod Set")
        static let enableSelectedMods = String(localized: "Enable Selected Mods")
        static let exportModSet = String(localized: "Export Mod Set...")
        static let importModSet = String(localized: "Import Mod Set...")
        static let editModSet = String(localized: "Edit Mod Set")
        static let modSetMenu = String(localized: "Mod Set")
        static let modsMenu = String(localized: "Mods")
        static let newModSet = String(localized: "New Mod Set")
        static let pruneExpiredArchives = String(localized: "Prune Expired Archives")
        static let refreshModsFolder = String(localized: "Refresh Mods Folder")
        static let restoreHistory = String(localized: "Restore History")
        static let shareModSet = String(localized: "Share Mod Set")
        static let restorePreviousVersion = String(localized: "Restore Previous Version")
        static let revealArchivedModsInFinder = String(localized: "Reveal Archived Mods in Finder")
        static let revealModsFolderInFinder = String(localized: "Reveal Mods Folder in Finder")
        static let revealSelectedModInFinder = String(localized: "Reveal Selected Mod in Finder")
        static let showModDetails = String(localized: "Show Mod Details")
    }

    enum Table {
        static let author = String(localized: "Author")
        static let mod = String(localized: "Mod")
        static let state = String(localized: "State")
        static let type = String(localized: "Type")
        static let updates = String(localized: "Updates")
        static let enable = String(localized: "Enable")
        static let disable = String(localized: "Disable")
        static let changedInThisSet = String(localized: "Changed in this set")
        static let revertToBaseSet = String(localized: "Revert to Base Set")
    }

    enum MenuBar {
        static let showItem = String(localized: "Show Menu Bar Item")
        static let noFolder = String(localized: "No Mods folder chosen")
        static let openSeedBox = String(localized: "Open Seed Box")
        static let openProblems = String(localized: "Open Problems")
        static let openWarnings = String(localized: "Open Warnings")
        static let openErrors = String(localized: "Open Errors")
        static let openRestoreHistory = String(localized: "Open Restore History")
        static let checkForUpdates = String(localized: "Check for Updates")
        static let lastSessionProblems = String(localized: "Last session had problems")

        static func currentSet(_ name: String) -> String {
            String(localized: "Mod Set: \(name)")
        }

        static func warnings(_ count: Int) -> String {
            String(localized: "\(count) Warnings")
        }

        static func errors(_ count: Int) -> String {
            String(localized: "\(count) Errors")
        }

        static func updates(_ count: Int) -> String {
            String(localized: "\(count) Updates")
        }
    }

    enum Spotlight {
        static let modSetDescription = String(localized: "Mod Set")
        static let smartModSetDescription = String(localized: "Smart Mod Set")

        static func version(_ version: String) -> String {
            String(localized: "Version \(version)")
        }
    }

    enum SeedBoxSet {
        static let tooLarge = String(localized: "This Seed Box Mod Set is too large to open safely.")
        static let malformedData = String(localized: "This file isn’t a valid Seed Box Mod Set.")
        static let unsupportedKind = String(localized: "This Seed Box file isn’t a Mod Set.")
        static let unsupportedVersion = String(localized: "This Seed Box file uses an older format that’s no longer supported.")
        static let futureVersion = String(localized: "This Seed Box file was made with a newer version of Seed Box. Update Seed Box to open it.")
        static let missingName = String(localized: "This Seed Box Mod Set is missing a name.")
        static let tooManyMods = String(localized: "This Seed Box Mod Set contains too many mod entries to open safely.")
        static let invalidContents = String(localized: "This Seed Box Mod Set contains an invalid name or identifier.")
    }

    enum Undo {
        static let enableMod = String(localized: "Enable Mod")
        static let disableMod = String(localized: "Disable Mod")
        static let enableMods = String(localized: "Enable Mods")
        static let disableMods = String(localized: "Disable Mods")
        static let deleteMod = String(localized: "Delete Mod")
        static let restoreMod = String(localized: "Restore Mod")
        static let applyModSet = String(localized: "Apply Mod Set")
        static let createModSet = String(localized: "Create Mod Set")
        static let renameModSet = String(localized: "Rename Mod Set")
        static let editModSet = String(localized: "Edit Mod Set")
        static let deleteModSet = String(localized: "Delete Mod Set")
        static let duplicateModSet = String(localized: "Duplicate Mod Set")
    }

    enum Toolbar {
        static let addingMods = String(localized: "Adding mods…")
        static let checkingMods = String(localized: "Checking mods…")
        static let activity = String(localized: "Activity")
        static let addMods = String(localized: "Add Mods")
        static let deleteMod = String(localized: "Delete Mod")
        static let hideDetails = String(localized: "Hide Details")
        static let modSet = String(localized: "Mod Set")
        static let problems = String(localized: "Problems")
        static let revealInFinder = String(localized: "Reveal in Finder")
        static let settings = String(localized: "Settings")
    }

    enum Settings {
        static let addingModsSection = String(localized: "Adding Mods")
        static let archivesSection = String(localized: "Archives")
        static let menuBarSection = String(localized: "Menu Bar")
        static let menuBarFooter = String(localized: "Show a Seed Box item in the menu bar for quick status and actions.")
        static let automaticallyPruneExpiredArchives = String(localized: "Automatically prune expired archives")
        static let smapiLogSection = String(localized: "SMAPI Log")
        static let logFolder = String(localized: "Log Folder")
        static let chooseLogFolder = String(localized: "Choose Log Folder…")
        static let smapiLogFooter = String(localized: "Seed Box reads SMAPI's log to show what happened in your last game session. The usual location is ~/.config/StardewValley/ErrorLogs.")
        static let diagnosticsSection = String(localized: "Diagnostics")
        static let storedDiagnostics = String(localized: "Stored Diagnostics")
        static let recentDiagnosticsAvailable = String(localized: "Recent Apple crash diagnostics are available.")
        static let diagnosticsFooter = String(localized: "Export a support bundle only when you choose to share diagnostics. The bundle includes safe app summaries and any locally stored Apple crash diagnostics.")
        static let exportDiagnostics = String(localized: "Export Diagnostics…")
        static let revealDiagnostics = String(localized: "Reveal Diagnostics")
        static let deleteDiagnostics = String(localized: "Delete Diagnostics")
        static let deleteDiagnosticsConfirmationTitle = String(localized: "Delete Stored Diagnostics?")
        static let deleteDiagnosticsConfirmationMessage = String(localized: "This permanently removes the Apple crash diagnostics stored by Seed Box.")
        static let modUpdatesSection = String(localized: "Mod Updates")
        static let checkForModUpdatesToggle = String(localized: "Check for mod updates over the network")
        static let modUpdatesPrivacyFooter = String(localized: "Each check sends the ID, version, and update keys of every mod to smapi.io, plus the IDs of missing mods that your mods list as required or optional. The request says it comes from Seed Box on a Mac, with the versions of Seed Box and SMAPI.")
        static let checkForUpdatesNow = String(localized: "Check Now")
        static let appUpdatesSection = String(localized: "Seed Box Updates")
        static let checkForAppUpdatesToggle = String(localized: "Check for Seed Box updates automatically")
        static let installAppUpdatesToggle = String(localized: "Download and install updates automatically")
        static let folder = String(localized: "Folder")
        static let folderAccess = String(localized: "Folder Access")
        static let keepArchivedMods = String(localized: "Keep archived mods")
        static let managedModsFolderSection = String(localized: "Managed Mods Folder")
        static let moveModFilesToTrashAfterAddingMods = String(localized: "Move mod files to trash after successfully adding mods")
        static let notSaved = String(localized: "Not saved")
        static let reveal = String(localized: "Reveal")
        static let saved = String(localized: "Saved")
        static let suppressAddModsSuccessNotification = String(localized: "Do not display notification after successfully adding mods")

        static func diagnosticPayloadCount(_ count: Int) -> String {
            String(localized: "\(count) files")
        }

        static func mostRecentDiagnostic(_ dateText: String) -> String {
            String(localized: "Most recent: \(dateText)")
        }

        static func days(_ count: Int) -> String {
            String(localized: "\(count) days")
        }
    }

    enum Alerts {
        static let deleteModTitle = String(localized: "Delete Mod?")
        static let deleteModSetTitle = String(localized: "Delete Mod Set?")
        static let dependencyWarning = String(localized: "Dependency Warning")
        static let disableAnyway = String(localized: "Disable Anyway")
        static let disableDependentMods = String(localized: "Disable Dependent Mods")
        static let enableAnyway = String(localized: "Enable Anyway")
        static let enableRequiredDependencies = String(localized: "Enable Required Dependencies")
        static let missingRequiredDependencies = String(localized: "Missing Required Dependencies")
        static let requiredByEnabledMods = String(localized: "Required by Enabled Mods")
        static let unresolvedRequiredDependencies = String(localized: "Unresolved Required Dependencies")
        static let applyAnyway = String(localized: "Apply Anyway")
        static let switchModSet = String(localized: "Switch")
        static let switchModSetMessage = String(localized: "This turns mods on and off to match it.")
        static let lastSessionNoticeTitle = String(localized: "Problems in Your Last Game Session")
        static let reviewProblems = String(localized: "Review Problems")
        static let notNow = String(localized: "Not Now")

        static func lastSessionSkippedMods(count: Int) -> String {
            String(localized: "SMAPI couldn't load \(count) mods.")
        }

        static func lastSessionErroringMods(count: Int) -> String {
            String(localized: "\(count) mods reported errors.")
        }

        static func deleteModMessage(_ modName: String, retentionDays: Int) -> String {
            String(localized: "Delete \(modName)? A restorable copy will be archived for \(retentionDays) days.")
        }

        static let importAction = String(localized: "Import")
        static let importTurnsOnEveryMod = String(localized: "It turns on every mod.")
        static let importChangesNoModsYet = String(localized: "Importing it doesn't turn any mods on or off yet.")

        static func importModSetTitle(_ setName: String) -> String {
            String(localized: "Import Mod Set “\(setName)”?")
        }

        static func importTurnsOffMods(count: Int) -> String {
            String(localized: "It turns off \(count) mods and turns on the others.")
        }

        static func importMissingMods(count: Int) -> String {
            String(localized: "\(count) of the mods it turns off aren't installed.")
        }

        static func importIsRenamed(to newName: String) -> String {
            String(localized: "You already have a Mod Set with this name, so this one will be called “\(newName)”.")
        }

        static func switchModSetTitle(_ setName: String) -> String {
            String(localized: "Switch to \(setName)?")
        }

        /// `dependentNames` are the sets that use the set as their base.
        static func deleteModSetMessage(_ setName: String, dependentNames: [String]) -> String {
            let question = String(localized: "Remove the saved mod set \(setName)?")
            guard !dependentNames.isEmpty else {
                return question
            }

            let names = Dependency.formattedList(dependentNames)
            let consequence = dependentNames.count == 1
                ? String(localized: "\(names) uses this set as its base. It will keep the same mods on and off.")
                : String(localized: "\(names) use this set as their base. They will keep the same mods on and off.")
            return "\(question)\n\n\(consequence)"
        }
    }

    enum Dependency {
        static func formattedList(_ values: [String]) -> String {
            ListFormatter.localizedString(byJoining: values)
        }

        static func enableWarning(modName: String, reasons: String) -> String {
            String(localized: "\(modName) can't load without the mods it requires. Would you like to enable it anyway?\n\n\(reasons)")
        }

        static func enableSelectedWarning(reasons: String) -> String {
            String(localized: "Some of the selected mods can't load without the mods they require. Would you like to enable them anyway?\n\n\(reasons)")
        }

        static func disableSelectedWarning(dependents: String) -> String {
            String(localized: "Other mods can't load without the selected ones. Would you like to disable the selected mods anyway?\n\n\(dependents)")
        }

        static func disableWarning(modName: String, dependentSummary: String, dependentCount: Int) -> String {
            if dependentCount == 1 {
                return String(localized: "\(dependentSummary) requires \(modName). Would you like to disable \(modName) anyway?")
            }
            return String(localized: "\(modName) is required by \(dependentSummary). Would you like to disable \(modName) anyway?")
        }

        static func singleModSetIssue(setName: String, modName: String, dependencySummary: String) -> String {
            String(localized: "Applying \(setName) will leave \(modName) with unresolved dependencies: \(dependencySummary). Apply anyway?")
        }

        static func multipleModSetIssues(setName: String, issueCount: Int, examples: String) -> String {
            String(localized: "Applying \(setName) will leave \(issueCount) mods with missing required dependencies. Apply anyway?\n\n\(examples)")
        }

        static func missing(displayName: String) -> String {
            String(localized: "\(displayName) is not installed")
        }

        static func missing(displayName: String, minimumVersion: String) -> String {
            String(localized: "\(displayName) \(minimumVersion) or newer is not installed")
        }

        static func disabled(displayName: String) -> String {
            String(localized: "\(displayName) is disabled")
        }

        static func disabled(displayName: String, minimumVersion: String) -> String {
            String(localized: "\(displayName) \(minimumVersion) or newer is disabled")
        }

        static func tooOld(displayName: String) -> String {
            String(localized: "\(displayName) is too old")
        }

        static func tooOld(displayName: String, installedVersion: String, minimumVersion: String) -> String {
            String(localized: "\(displayName) \(installedVersion) is older than required \(minimumVersion)")
        }
    }

    enum Mods {
        static let contentPatcher = String(localized: "Content Patcher")
        static let curseForge = String(localized: "CurseForge")
        static let disabled = String(localized: "Disabled")
        static let enabled = String(localized: "Enabled")
        static let github = String(localized: "GitHub")
        static let modDrop = String(localized: "ModDrop")
        static let nexus = String(localized: "Nexus")
        static let notLinked = String(localized: "Not linked")
        static let notInstalled = String(localized: "Not installed")
        static let smapi = String(localized: "SMAPI")
        static let unknown = String(localized: "Unknown")
        static let unknownAuthor = String(localized: "Unknown author")
        static let unknownVersion = String(localized: "Unknown version")

        static func missingRequiredDependencies(_ summary: String) -> String {
            String(localized: "Missing required: \(summary)")
        }

        static func missingOptionalDependencies(_ summary: String) -> String {
            String(localized: "Missing optional: \(summary)")
        }
    }

    enum Status {
        static let chooseModFoldersOrZipArchives = String(localized: "Choose one or more mod folders or ZIP archives.")
        static let chooseModsFolderBeforeCreating = String(localized: "Choose the Mods folder before creating it.")
        static let chooseModsFolderBeforeManaging = String(localized: "Choose the Mods folder before managing mods.")
        static let chooseArchivedModsToRestore = String(localized: "Choose one or more archived mods to restore.")
        static let chooseArchivedModsToDelete = String(localized: "Choose one or more archived mods to delete.")
        static let modsFolderChangedRefreshed = String(localized: "Mods folder changed. Refreshed mod list.")
        static let modsFolderMissingChooseAgain = String(localized: "The Mods folder is missing. Choose it again from Settings.")
        static let noModFoldersInstalled = String(localized: "No mod folders were installed.")
        static let setNameCannotBeEmpty = String(localized: "Set name cannot be empty.")

        static func addedModFolders(count: Int) -> String {
            String(localized: "Added \(count) mod folders.")
        }

        static func addedModFoldersSentence(count: Int) -> String {
            String(localized: "Added \(count) mod folders.")
        }

        static func alreadyInstalledMod(_ displayName: String) -> String {
            String(localized: "\(displayName) is already installed.")
        }

        static func appliedSet(_ setName: String, changedCount: Int) -> String {
            String(localized: "Applied \(setName) (\(changedCount) changes).")
        }

        static func chooseFolderNamed(_ folderName: String) -> String {
            String(localized: "Choose the folder named \(folderName).")
        }

        static func chooseModsFolderAgain(_ errorDescription: String) -> String {
            String(localized: "Choose the Mods folder again. \(errorDescription)")
        }

        static func couldNotAddMods(_ errorDescription: String) -> String {
            String(localized: "Could not add mods: \(errorDescription)")
        }

        static func couldNotApplySet(_ errorDescription: String) -> String {
            String(localized: "Could not apply set: \(errorDescription)")
        }

        static func couldNotChooseMods(_ errorDescription: String) -> String {
            String(localized: "Could not choose mods: \(errorDescription)")
        }

        static func couldNotChooseModsFolder(_ errorDescription: String) -> String {
            String(localized: "Could not choose Mods folder: \(errorDescription)")
        }

        static func couldNotPreviewMods(_ errorDescription: String) -> String {
            String(localized: "Could not preview mods: \(errorDescription)")
        }

        static func couldNotCreateModFolder(_ errorDescription: String) -> String {
            String(localized: "Could not create mod folder: \(errorDescription)")
        }

        static func couldNotCreateModSet(_ errorDescription: String) -> String {
            String(localized: "Could not create mod set: \(errorDescription)")
        }

        static func couldNotDeleteMod(_ modName: String, errorDescription: String) -> String {
            String(localized: "Could not delete \(modName): \(errorDescription)")
        }

        static func couldNotDeleteModSet(_ errorDescription: String) -> String {
            String(localized: "Could not delete mod set: \(errorDescription)")
        }

        static func couldNotPruneArchivedMods(_ errorDescription: String) -> String {
            String(localized: "Could not prune archived mods: \(errorDescription)")
        }

        static func couldNotReadModSets(_ errorDescription: String) -> String {
            String(localized: "Could not read mod sets: \(errorDescription)")
        }

        static func savedSearchesPreserved(_ fileName: String) -> String {
            String(localized: "Saved searches could not be loaded. The original file was preserved as \(fileName).")
        }

        static func couldNotPreserveSavedSearches(_ errorDescription: String) -> String {
            String(localized: "Saved searches could not be loaded, and the original file could not be preserved: \(errorDescription)")
        }

        static func couldNotReadArchivedMods(_ errorDescription: String) -> String {
            String(localized: "Could not read archived mods: \(errorDescription)")
        }

        static func couldNotReadMods(_ errorDescription: String) -> String {
            String(localized: "Could not read mods: \(errorDescription)")
        }

        static func couldNotReconcileAddedMods(_ errorDescription: String) -> String {
            String(localized: "Could not reconcile added mods: \(errorDescription)")
        }

        static func couldNotRestoreArchivedMods(_ errorDescription: String) -> String {
            String(localized: "Could not restore archived mods: \(errorDescription)")
        }

        static func couldNotDeleteArchivedMods(_ errorDescription: String) -> String {
            String(localized: "Could not delete archived mods: \(errorDescription)")
        }

        static func couldNotRestoreSavedFolderAccess(_ errorDescription: String) -> String {
            String(localized: "Could not restore saved folder access: \(errorDescription)")
        }

        static func couldNotRevealArchivedMods(_ errorDescription: String) -> String {
            String(localized: "Could not reveal archived mods: \(errorDescription)")
        }

        static func couldNotRevealMod(_ modName: String, errorDescription: String) -> String {
            String(localized: "Could not reveal \(modName): \(errorDescription)")
        }

        static func couldNotRevealModsFolder(_ errorDescription: String) -> String {
            String(localized: "Could not reveal Mods folder: \(errorDescription)")
        }

        static func couldNotRevealDiagnostics(_ errorDescription: String) -> String {
            String(localized: "Could not reveal diagnostics: \(errorDescription)")
        }

        static func couldNotSaveFolderAccess(_ errorDescription: String) -> String {
            String(localized: "Could not save folder access: \(errorDescription)")
        }

        static func couldNotSaveModSet(_ errorDescription: String) -> String {
            String(localized: "Could not save mod set: \(errorDescription)")
        }

        static func couldNotUpdateMod(_ modName: String, errorDescription: String) -> String {
            String(localized: "Could not update \(modName): \(errorDescription)")
        }

        static func couldNotWatchModsFolder(_ errorDescription: String) -> String {
            String(localized: "Could not watch Mods folder: \(errorDescription)")
        }

        static let couldNotApplySetSelectionMissing = String(localized: "Could not apply set: selection is missing.")

        static func exportedDiagnostics(fileCount: Int) -> String {
            String(localized: "Exported diagnostics support bundle with \(fileCount) files.")
        }

        static func exportedModSet(_ setName: String) -> String {
            String(localized: "Exported mod set \(setName).")
        }

        static func couldNotExportDiagnostics(_ errorDescription: String) -> String {
            String(localized: "Could not export diagnostics: \(errorDescription)")
        }

        static func couldNotExportModSet(_ errorDescription: String) -> String {
            String(localized: "Could not export mod set: \(errorDescription)")
        }

        static let deletedDiagnostics = String(localized: "Deleted stored diagnostics.")

        static func couldNotDeleteDiagnostics(_ errorDescription: String) -> String {
            String(localized: "Could not delete diagnostics: \(errorDescription)")
        }

        static func prunedExpiredArchives(count: Int) -> String {
            String(localized: "Pruned \(count) expired archive folders.")
        }

        static func deletedArchivedMods(count: Int) -> String {
            if count == 1 {
                return String(localized: "Deleted 1 archived mod.")
            }

            return String(localized: "Deleted \(count) archived mods.")
        }

        static func createdModFolder(_ path: String) -> String {
            String(localized: "Created \(path).")
        }

        static func createdModSet(_ setName: String) -> String {
            String(localized: "Created mod set \(setName).")
        }

        static func importedModSet(_ setName: String) -> String {
            String(localized: "Imported mod set \(setName).")
        }

        static func couldNotImportModSet(_ errorDescription: String) -> String {
            String(localized: "Could not import mod set: \(errorDescription)")
        }

        static func deletedModArchived(_ modName: String) -> String {
            String(localized: "Deleted \(modName). Archived a restorable copy.")
        }

        static func deletedModSet(_ setName: String) -> String {
            String(localized: "Deleted mod set \(setName).")
        }

        static func duplicatedSelectedMod(_ displayName: String) -> String {
            String(localized: "Skipped \(displayName) because it was duplicated in the selected sources.")
        }

        static func enabledMod(_ modName: String) -> String {
            String(localized: "Enabled \(modName).")
        }

        static func disabledMod(_ modName: String) -> String {
            String(localized: "Disabled \(modName).")
        }

        static func enabledMods(count: Int) -> String {
            String(localized: "Enabled \(count) mods.")
        }

        static let checkingForModUpdates = String(localized: "Checking for mod updates…")

        static let modsUpToDate = String(localized: "All mods are up to date.")

        static let enableModUpdateChecksFirst = String(localized: "Enable network update checks to check for mod updates.")

        static let noModsToCheckForUpdates = String(localized: "No installed mods declare a unique ID to check for updates.")

        static func modUpdatesAvailable(count: Int) -> String {
            String(localized: "Updates are available for \(count) mods.")
        }

        static func couldNotCheckForModUpdates(_ errorDescription: String) -> String {
            String(localized: "Couldn't check for mod updates: \(errorDescription)")
        }

        static func smapiUpdateAvailable(_ version: String) -> String {
            String(localized: "SMAPI \(version) is available.")
        }

        static func keptAndArchivedDuplicates(keptName: String, count: Int) -> String {
            String(localized: "Kept \(keptName) and archived \(count) duplicate copies.")
        }

        static func couldNotResolveDuplicates(_ errorDescription: String) -> String {
            String(localized: "Couldn't archive duplicate copies: \(errorDescription)")
        }

        static func couldNotPreserveConfigs(_ modNames: String) -> String {
            String(localized: "Couldn't carry settings forward for \(modNames); the previous settings remain in the archive.")
        }

        static let bisectionNeedsMoreMods = String(localized: "Enable at least two mods to search for a problem mod.")

        static let noSMAPILogFound = String(localized: "No SMAPI log was found in the chosen folder yet.")

        static func couldNotChooseLogFolder(_ errorDescription: String) -> String {
            String(localized: "Couldn't choose the log folder: \(errorDescription)")
        }

        static func readingSMAPILogs(from path: String) -> String {
            String(localized: "Reading SMAPI logs from \(path).")
        }

        static let bisectionCleared = String(localized: "None of the tested mods caused the problem. Your mods were restored.")

        static let bisectionCancelled = String(localized: "Problem search cancelled. Your mods were restored.")

        static let bisectionFolderUnreachable = String(localized: "The problem search ended because Seed Box can't reach the Mods folder it was using. Some mods in that folder may still be disabled. To put them back, choose that folder again and apply your Mod Set.")

        static func bisectionProgress(step: Int, suspectCount: Int) -> String {
            String(localized: "Problem search step \(step): \(suspectCount) mods still suspected.")
        }

        static func bisectionIdentified(_ modName: String) -> String {
            String(localized: "Identified \(modName) as the likely problem. It was left disabled and your other mods were restored.")
        }

        static func bisectionNarrowedToGroup(_ modNames: String) -> String {
            String(localized: "The problem comes from one of: \(modNames). Your mods were restored.")
        }

        static func couldNotUpdateBisection(_ errorDescription: String) -> String {
            String(localized: "Couldn't update mods for the problem search: \(errorDescription)")
        }

        static func disabledMods(count: Int) -> String {
            String(localized: "Disabled \(count) mods.")
        }

        static func renamedSet(to setName: String) -> String {
            String(localized: "Renamed set to \(setName).")
        }

        static func changedBaseSet(of setName: String, to baseSetName: String) -> String {
            String(localized: "Changed the base set of \(setName) to \(baseSetName).")
        }

        static func removedBaseSet(from setName: String) -> String {
            String(localized: "\(setName) no longer has a base set.")
        }

        static func restoredArchivedMods(count: Int) -> String {
            String(localized: "Restored \(count) archived mods.")
        }

        static func restoredMod(_ modName: String) -> String {
            String(localized: "Restored \(modName).")
        }

        static func restoredModArchivedCurrent(_ modName: String) -> String {
            String(localized: "Restored \(modName). Archived current copy.")
        }

        static func noPreviousVersionAvailable(_ modName: String) -> String {
            String(localized: "No previous version of \(modName) is available.")
        }

        static func selectedFolder(_ path: String) -> String {
            String(localized: "Selected \(path).")
        }

        static func skippedAlreadyInstalledMods(count: Int) -> String {
            String(localized: "Skipped \(count) already installed mods.")
        }

        static func skippedDuplicatedSelectedMods(count: Int) -> String {
            String(localized: "Skipped \(count) duplicated selected mods.")
        }

        static func replacedMod(
            _ displayName: String,
            previousVersion: String?,
            installedVersion: String?,
            replacementKind: ModReplacementKind
        ) -> String {
            switch replacementKind {
            case .update:
                switch (previousVersion, installedVersion) {
                case (.some(let previousVersion), .some(let installedVersion)):
                    return String(localized: "Updated \(displayName) from \(previousVersion) to \(installedVersion). Archived previous copy.")
                case (.none, .some(let installedVersion)):
                    return String(localized: "Updated \(displayName) to \(installedVersion). Archived previous copy.")
                default:
                    return String(localized: "Updated \(displayName). Archived previous copy.")
                }
            case .reinstall:
                if let installedVersion {
                    return String(localized: "Reinstalled \(displayName) \(installedVersion). Archived previous copy.")
                }
                return String(localized: "Reinstalled \(displayName). Archived previous copy.")
            case .downgrade:
                switch (previousVersion, installedVersion) {
                case (.some(let previousVersion), .some(let installedVersion)):
                    return String(localized: "Downgraded \(displayName) from \(previousVersion) to \(installedVersion). Archived previous copy.")
                case (.none, .some(let installedVersion)):
                    return String(localized: "Downgraded \(displayName) to \(installedVersion). Archived previous copy.")
                default:
                    return String(localized: "Downgraded \(displayName). Archived previous copy.")
                }
            case .replace:
                return String(localized: "Replaced \(displayName). Archived previous copy.")
            }
        }

        static func updatedModFolders(count: Int) -> String {
            String(localized: "Updated \(count) mod folders.")
        }

        static func updatedModSet(after changeMessage: String, setName: String) -> String {
            String(localized: "\(changeMessage) Updated \(setName).")
        }
    }

    enum ImportPreview {
        static let actionColumn = String(localized: "Action")
        static let detailsColumn = String(localized: "Details")
        static let cancel = String(localized: "Cancel")
        static let downgrade = String(localized: "Downgrade")
        static let duplicate = String(localized: "ImportPreview.duplicate", defaultValue: "Duplicate")
        static let duplicateSelection = String(localized: "Another selected item already installs this mod.")
        static let install = String(localized: "Install")
        static let installAction = String(localized: "Install")
        static let installedVersionColumn = String(localized: "Installed")
        static let modColumn = String(localized: "Mod")
        static let reinstall = String(localized: "Reinstall")
        static let replace = String(localized: "Replace")
        static let restoreNote = String(localized: "Existing mods will be archived first, so you can restore the previous version if needed.")
        static let selectedVersionColumn = String(localized: "Selected")
        static let skip = String(localized: "Skip")
        static let title = String(localized: "Review Mods")
        static let typeColumn = String(localized: "Type")
        static let update = String(localized: "Update")

        static func summary(itemCount: Int, installableCount: Int) -> String {
            String(localized: "\(itemCount) mods found. \(installableCount) will be installed or replaced.")
        }

        static func alreadyInstalled(_ folderName: String) -> String {
            String(localized: "Already installed as \(folderName).")
        }

        static func willDowngrade(_ folderName: String) -> String {
            String(localized: "Will archive and downgrade \(folderName).")
        }

        static func willInstall(_ folderName: String) -> String {
            String(localized: "Will install as \(folderName).")
        }

        static func willReinstall(_ folderName: String) -> String {
            String(localized: "Will archive and reinstall \(folderName).")
        }

        static func willReplace(_ folderName: String) -> String {
            String(localized: "Will archive and replace \(folderName).")
        }

        static func willUpdate(_ folderName: String) -> String {
            String(localized: "Will archive and update \(folderName).")
        }
    }

    enum ModInspector {
        static let archived = String(localized: "Archived")
        static let archiveSection = String(localized: "Archive")
        static let archivedMods = String(localized: "Archived Mods")
        static let archiveSize = String(localized: "Archive Size")
        static let author = String(localized: "Author")
        static let dependenciesSection = String(localized: "Dependencies")
        static let detailsSection = String(localized: "Details")
        static let disabled = String(localized: "Disabled")
        static let duplicatesSection = String(localized: "Duplicates")
        static let entryDll = String(localized: "Entry DLL")
        static let folder = String(localized: "Folder")
        static let minimumApiVersion = String(localized: "Minimum SMAPI")
        static let missing = String(localized: "Missing")
        static let noDependencies = String(localized: "No dependencies.")
        static let noDependents = String(localized: "No enabled mods require this mod.")
        static let noPreviousVersion = String(localized: "No previous version is archived.")
        static let optionalDependency = String(localized: "Optional")
        static let previousVersion = String(localized: "Previous Version")
        static let pruneExpiredArchives = String(localized: "Prune Expired Archives")
        static let viewUpdatePage = String(localized: "View Update Page")

        static func updateAvailable(_ version: String) -> String {
            String(localized: "Version \(version) is available.")
        }
        static let requiredBySection = String(localized: "Required By")
        static let requiredDependency = String(localized: "Required")
        static let restorePreviousVersion = String(localized: "Restore Previous Version")
        static let reveal = String(localized: "Reveal")
        static let satisfied = String(localized: "Satisfied")
        static let state = String(localized: "State")
        static let type = String(localized: "Type")
        static let uniqueID = String(localized: "Unique ID")
        static let updateKeys = String(localized: "Update Keys")
        static let updateSource = String(localized: "Update Source")
        static let versionTooOld = String(localized: "Version too old")

        static func installedVersion(_ version: String) -> String {
            String(localized: "Installed \(version)")
        }

        static func minimumVersion(_ version: String) -> String {
            String(localized: "Requires \(version)+")
        }
    }

    enum ModSetComparison {
        static let changeColumn = String(localized: "Change")
        static let close = String(localized: "Close")
        static let disable = String(localized: "Disable")
        static let enable = String(localized: "Enable")
        static let modColumn = String(localized: "Mod")
        static let noChanges = String(localized: "No changes")
        static let typeColumn = String(localized: "Type")
        static let versionColumn = String(localized: "Version")

        static func summary(enableCount: Int, disableCount: Int) -> String {
            String(localized: "\(enableCount) mods will be enabled. \(disableCount) mods will be disabled.")
        }

        static func title(_ setName: String) -> String {
            String(localized: "Compare \(setName)")
        }
    }

    enum SourceCleanup {
        static let fileNoLongerExists = String(localized: "File no longer exists.")
        static let fileChangedSinceImport = String(
            localized: "The original file changed after Seed Box added it, so it was left in place."
        )
        static let keepFiles = String(localized: "Keep Files")
        static let modsAddedTitle = String(localized: "Mods Added")
        static let moveOriginalFilesToTrashTitle = String(localized: "Move Original Files to Trash?")
        static let moveToTrash = String(localized: "Move to Trash")
        static let ok = String(localized: "OK")
        static let rememberChoice = String(localized: "Remember my choice")

        static func selectedItemText(count: Int) -> String {
            String(localized: "\(count) original selected items")
        }

        static func moveSelectedItemsQuestion(count: Int) -> String {
            String(localized: "Move \(count) original selected items to the Trash?")
        }

        static func couldNotMoveOriginalFilesToTrash(count: Int) -> String {
            String(localized: "Could not move \(count) original files to the Trash.")
        }

        static func movedOriginalFilesToTrash(movedCount: Int, failedCount: Int) -> String {
            if failedCount == 0 {
                return String(localized: "Moved \(movedCount) original files to the Trash.")
            }

            switch (movedCount, failedCount) {
            case (1, 1):
                return String(localized: "Moved 1 original file to the Trash. Could not move 1 original file.")
            case (1, _):
                return String(localized: "Moved 1 original file to the Trash. Could not move \(failedCount) original files.")
            case (_, 1):
                return String(localized: "Moved \(movedCount) original files to the Trash. Could not move 1 original file.")
            default:
                return String(localized: "Moved \(movedCount) original files to the Trash. Could not move \(failedCount) original files.")
            }
        }
    }

    enum Problems {
        static let savedDataSection = String(localized: "Saved Data")
        static let interruptedMove = String(localized: "Interrupted Folder Change")
        static let dependenciesSection = String(localized: "Dependencies")
        static let duplicatesSection = String(localized: "Duplicates")
        static let invalidFoldersSection = String(localized: "Invalid Folders")
        static func getMod(_ displayName: String) -> String {
            String(localized: "Get \(displayName)")
        }

        static let keepNewestCopy = String(localized: "Keep Newest Copy")
        static let findProblemMod = String(localized: "Find Problem Mod…")
        static let smapiCompatibilitySection = String(localized: "SMAPI Compatibility")
        static let lastSessionSection = String(localized: "Last Game Session")
        static let disable = String(localized: "Disable")

        static func skippedLastSession(_ reason: String) -> String {
            String(localized: "SMAPI skipped this mod because \(reason)")
        }

        static func lastSessionErrors(count: Int) -> String {
            String(localized: "\(count) errors in the last game session.")
        }

        static func fromGameSession(_ formattedDate: String) -> String {
            String(localized: "From the game session on \(formattedDate).")
        }

        static func requiresNewerSMAPI(minimumVersion: String, installedVersion: String) -> String {
            String(localized: "Requires SMAPI \(minimumVersion) or newer; \(installedVersion) is installed.")
        }

        static let leftoverFolder = String(localized: "This folder was left over when adding mods, and Seed Box couldn't delete it. To delete it in Finder, press Shift-Command-Period to show hidden files.")
        static let linkedFolder = String(localized: "This folder is a link to another location, so Seed Box doesn't manage it.")
        static let missingManifest = String(localized: "No manifest.json was found in this folder.")
        static let noProblems = String(localized: "No problems")
        static let title = String(localized: "Problems")
    }

    enum Activity {
        static let actionColumn = String(localized: "Action")
        static let summaryColumn = String(localized: "Summary")
        static let timeColumn = String(localized: "Time")
        static let title = String(localized: "Activity")
    }

    enum RestoreHistory {
        static let allArchives = String(localized: "All")
        static let archivedColumn = String(localized: "Archived")
        static let deleted = String(localized: "Deleted")
        static let deletePermanently = String(localized: "Delete Permanently")
        static let folderColumn = String(localized: "Folder")
        static let modColumn = String(localized: "Mod")
        static let noArchivedMods = String(localized: "No archived mods")
        static let noMatchingArchivedMods = String(localized: "No matching archived mods")
        static let pruneExpiredArchives = String(localized: "Prune Expired Archives")
        static let quickLookManifest = String(localized: "Quick Look Manifest")
        static let quickLookSettings = String(localized: "Quick Look Settings")
        static let reasonColumn = String(localized: "Reason")
        static let restore = String(localized: "Restore")
        static let revealInFinder = String(localized: "Reveal in Finder")
        static let searchPlaceholder = String(localized: "Search archived mods")
        static let title = String(localized: "Restore History")
        static let unknownDate = String(localized: "Unknown date")
        static let updated = String(localized: "Updated")
        static let versionColumn = String(localized: "Version")

        static func deleteConfirmationTitle(count: Int) -> String {
            if count == 1 {
                return String(localized: "Delete Archived Mod Permanently?")
            }

            return String(localized: "Delete \(count) Archived Mods Permanently?")
        }

        static func deleteConfirmationMessage(count: Int) -> String {
            if count == 1 {
                return String(localized: "This removes the archived copy from Restore History. You cannot restore it afterward.")
            }

            return String(localized: "This removes the selected archived copies from Restore History. You cannot restore them afterward.")
        }

        static func filteredSummary(count: Int, total: Int) -> String {
            String(localized: "\(count) of \(total) shown")
        }

        static func summary(count: Int, size: String) -> String {
            if count == 1 {
                return String(localized: "1 archived mod, \(size)")
            }

            return String(localized: "\(count) archived mods, \(size)")
        }

        static func currentlyInstalled(_ version: String) -> String {
            String(localized: "Currently installed: \(version)")
        }

        // MARK: Comparison

        static let comparisonHeading = String(localized: "Compared to installed version")
        static let comparisonNotInstalled = String(localized: "This mod is not currently installed, so there is nothing to compare.")
        static let comparisonMatches = String(localized: "This archived copy matches the installed version.")
        static let comparisonArchivedOlder = String(localized: "This archived copy is older than the installed version.")
        static let comparisonArchivedNewer = String(localized: "This archived copy is newer than the installed version.")
        static let comparisonSameVersion = String(localized: "Same version as installed, with other differences.")
        static let comparisonSelectOne = String(localized: "Select a single archived mod to compare it with the installed version.")
        static let comparisonInstalledColumn = String(localized: "Installed")
        static let comparisonFieldName = String(localized: "Name")
        static let comparisonFieldUniqueID = String(localized: "Unique ID")
        static let comparisonFieldUpdateKeys = String(localized: "Update Keys")
        static let comparisonFieldContentPack = String(localized: "Content Pack For")
        static let comparisonNoValue = String(localized: "—")

    }

    enum Bisection {
        static let title = String(localized: "Find Problem Mod")
        static let currentTest = String(localized: "Current Test")
        static let enabledForTest = String(localized: "Enabled for this test")
        static let disabledForTest = String(localized: "Disabled for this test")
        static let remainingSuspects = String(localized: "Still suspected")
        static let next = String(localized: "Next")
        static let howThisEnds = String(localized: "How this ends")
        static let safety = String(localized: "Safety")
        static let noMods = String(localized: "None")
        static let startHelp = String(localized: "Start a guided search that temporarily changes which enabled mods load. When it ends, your mods go back to how they were, except that a mod it identifies stays disabled.")
        static let nextAction = String(localized: "Launch Stardew Valley with this test setup. After you know whether the problem still happens, return here and choose a result.")
        static let endingExplanation = String(localized: "If Seed Box identifies one likely culprit, that mod is left disabled and your other mods are restored. If the search narrows to a group, finds no culprit, or is cancelled, your original mod states are restored.")
        static let safetyNote = String(localized: "Seed Box changes mod states only for the active test. When the search ends, your mods go back to how they were, except that a mod it identifies stays disabled.")
        static let problemStillHappens = String(localized: "Problem Still Happens")
        static let problemGone = String(localized: "Problem Is Gone")
        static let cancelSearch = String(localized: "Cancel Search")

        static func stepSummary(
            step: Int,
            estimatedTotalSteps: Int,
            suspectCount: Int,
            testingCount: Int
        ) -> String {
            String(localized: "Step \(step) of about \(estimatedTotalSteps): \(suspectCount) mods still suspected, \(testingCount) enabled for this test.")
        }
    }

    enum Help {
        static let menuItem = String(localized: "Seed Box Help")
        static let reportAProblem = String(localized: "Report a Problem…")
        static let windowTitle = String(localized: "Seed Box Help")
        static let gettingStartedTitle = String(localized: "Getting Started")
        static let gettingStartedBody = String(localized: "Seed Box manages the mods in your Stardew Valley Mods folder. Choose the folder once and Seed Box keeps watch over it — even changes made outside the app are noticed.")
        static let addingModsTitle = String(localized: "Adding Mods")
        static let addingModsBody = String(localized: "Drag mod folders or downloaded ZIP archives into the window. Seed Box previews every install before touching anything, archives whatever it replaces, and keeps your settings when a mod is updated.")
        static func recentMods(dayCount: Int) -> String {
            String(localized: "Recently Added and Recently Updated show the mods you added or updated in the last \(dayCount) days.")
        }

        static let modSetsTitle = String(localized: "Mod Sets")
        static let modSetsBody = String(localized: "A mod set remembers which mods are enabled. Switch sets to swap loadouts before launching the game; changes made while a custom set is active are saved back into it.")
        static let updatesTitle = String(localized: "Updates")
        static let updatesBody = String(localized: "Seed Box compares your installed mods against smapi.io when update checks are enabled. Available updates appear in the Updates column and in each mod's details. Seed Box checks; you choose what to download and install.")
        static let restoreHistoryTitle = String(localized: "Restore History")
        static let restoreHistoryBody = String(localized: "When Seed Box deletes, updates, or replaces a mod, it archives the previous copy in Restore History. Search or filter archives, restore a previous version, reveal the archive folder, or permanently remove archived copies you no longer need. Seed Box keeps these copies for 30 days, unless you change that in Settings.")
        static let smapiLogTitle = String(localized: "SMAPI Logs")
        static let smapiLogBody = String(localized: "Choose SMAPI's ErrorLogs folder in Settings if you want Seed Box to read the latest game log. Seed Box uses that local log to show last-session load errors and to offer guided troubleshooting after a bad launch.")
        static let troubleshootingTitle = String(localized: "When Something Breaks")
        static let troubleshootingBody = String(localized: "Open Problems in the toolbar to see errors, warnings, duplicates, SMAPI version issues, and last-session log findings. If the game misbehaves and no mod is named, use Find Problem Mod. You start the game for each test and say whether the problem still happens, and Seed Box narrows down the cause. When the search ends, your mods go back to how they were, except that a mod it identifies stays disabled.")
        static let diagnosticsBody = String(localized: "Seed Box keeps Apple MetricKit diagnostics locally for crash-awareness support. Export a diagnostics bundle from Settings only when you choose to share it; Seed Box never sends diagnostics automatically.")
        static let appUpdatesPrivacy = String(localized: "This download of Seed Box also checks GitHub for new versions of itself. That check is an ordinary download request that includes Seed Box's version number.")
        static let privacyTitle = String(localized: "Privacy")
        static let privacyBody = String(localized: "Seed Box keeps mod management local. When update checks are enabled, each check sends the ID, version, and update keys of every mod to smapi.io, plus the IDs of missing mods that your mods list as required or optional, so Seed Box can link to them. The request says it comes from Seed Box on a Mac, with the versions of Seed Box and SMAPI. Seed Box has no accounts, analytics, tracking, or automatic diagnostic uploads.")
        static let supportTitle = String(localized: "Report a Problem")
        static let supportBody = String(localized: "Found a bug or need help? Report it on GitHub and describe what you were doing when it happened. If diagnostics are relevant, export a support bundle from Settings and choose whether to attach it.")
        static let openIssues = String(localized: "Open GitHub Issues")
    }

    enum AuditActions {
        static let archivesPruned = String(localized: "Archives Pruned")
        static let duplicatesResolved = String(localized: "Duplicates Resolved")
        static let problemSearch = String(localized: "Problem Search")
        static let logFolderSelected = String(localized: "Log Folder Selected")
        static let modUpdatesChecked = String(localized: "Mod Updates Checked")
        static let modDeleted = String(localized: "Mod Deleted")
        static let modDisabled = String(localized: "Mod Disabled")
        static let modEnabled = String(localized: "Mod Enabled")
        static let modMovedToTrash = String(localized: "Mod Moved to Trash")
        static let modRestored = String(localized: "Mod Restored")
        static let modSetApplied = String(localized: "Mod Set Applied")
        static let modSetBaseChanged = String(localized: "Mod Set Base Changed")
        static let modSetCreated = String(localized: "Mod Set Created")
        static let modSetImported = String(localized: "Mod Set Imported")
        static let modSetDeleted = String(localized: "Mod Set Deleted")
        static let modSetRenamed = String(localized: "Mod Set Renamed")
        static let modsAdded = String(localized: "Mods Added")
        static let modsFolderCreated = String(localized: "Mods Folder Created")
        static let modsFolderSelected = String(localized: "Mods Folder Selected")
        static let modsInstallSkipped = String(localized: "Mods Install Skipped")
        static let modsUpdated = String(localized: "Mods Updated")
        static let sourceFilesMovedToTrash = String(localized: "Source Files Moved to Trash")
    }

    enum Errors {
        static let noSavedFolderAccess = String(localized: "No saved folder access was found.")
        static let ready = String(localized: "Ready")
        static let needsSetup = String(localized: "Needs setup")
        static let seedBoxManagesDefaultModsFolder = String(localized: "Seed Box manages the default Mods folder.")

        static func disabledFolderNameCannotBeEnabled(_ name: String) -> String {
            String(localized: "The disabled folder name \(name) cannot be enabled safely.")
        }

        static func duplicateModSetName(_ name: String) -> String {
            String(localized: "A mod set named \(name) already exists.")
        }

        static func baseSetUnavailable(for setName: String) -> String {
            String(localized: "The chosen base set is no longer available for \(setName).")
        }

        static func modAlreadyExists(at path: String) -> String {
            String(localized: "A mod already exists at \(path).")
        }

        static func hasEnabledAndDisabledCopies(folderName: String) -> String {
            String(localized: "\(folderName) is in the Mods folder twice, once enabled and once disabled. Remove one copy, then try again. Problems lists duplicate mods.")
        }

        static func modFolderDoesNotExist(at path: String) -> String {
            String(localized: "The mod folder does not exist at \(path).")
        }

        static func archivedModOutsideArchive(at path: String) -> String {
            String(localized: "The archived mod is outside Seed Box's archive folder at \(path).")
        }

        static func interruptedMoveCouldNotBeUndone(folderPaths: [String]) -> String {
            let explanation = String(localized: "A change to your mod folders was interrupted, and Seed Box couldn't undo it. Check these folders:")
            return ([explanation] + folderPaths).joined(separator: "\n")
        }

        static let interruptedMoveRecordUnusable = String(localized: "A change to your mod folders was interrupted, and Seed Box couldn't use its record of it. Check your Mods folder and Restore History.")
        static let interruptedMoveMustBeUndoneFirst = String(localized: "Seed Box must first undo a change to your mod folders that was interrupted. Open Problems for details.")

        static func interruptedMoveInAnotherFolderNeeds(_ modName: String) -> String {
            String(localized: "A change in another Mods folder was interrupted, and \(modName) may be the only copy of that mod. Choose that folder again first, so Seed Box can undo the change.")
        }

        static func modSetNotFound(_ id: String) -> String {
            String(localized: "Mod set \(id) was not found.")
        }

        static func importHasTooManyFiles(_ sourceName: String, limit: Int) -> String {
            String(localized: "Couldn't import \(sourceName) because it contains more than \(limit) files.")
        }

        static func importExpandsTooLarge(_ sourceName: String, limitText: String) -> String {
            String(localized: "Couldn't import \(sourceName) because its contents exceed \(limitText).")
        }

        static func tooManyImportSources(limit: Int) -> String {
            String(localized: "Choose no more than \(limit) mod folders or ZIP archives at once.")
        }

        static func importSelectionHasTooManyFiles(limit: Int) -> String {
            String(localized: "Couldn't import this selection because it contains more than \(limit) files.")
        }

        static func importSelectionExpandsTooLarge(limitText: String) -> String {
            String(localized: "Couldn't import this selection because its contents exceed \(limitText).")
        }

        static func archiveContainsUnsafePath(_ archiveName: String, path: String) -> String {
            String(localized: "Couldn't extract \(archiveName) because \(path) is an unsafe path.")
        }

        static func importContainsSymbolicLink(_ itemName: String) -> String {
            String(localized: "Couldn't import \(itemName) because mod imports can't contain symbolic links.")
        }

        static func importContainsUnsupportedFile(_ itemName: String) -> String {
            String(localized: "Couldn't import \(itemName) because it contains an unsupported file type.")
        }

        static func notEnoughSpaceToImport(
            _ sourceName: String,
            requiredText: String
        ) -> String {
            String(localized: "Couldn't import \(sourceName) because Seed Box needs at least \(requiredText) of available space.")
        }

        static func noInstallableMods(at path: String) -> String {
            String(localized: "No installable mod folders were found in \(path).")
        }

        static func savedFolderAccessCouldNotBeRestored(_ reason: String) -> String {
            String(localized: "Saved folder access could not be restored: \(reason)")
        }

        static func couldNotWatch(_ path: String, reason: String) -> String {
            String(localized: "Could not watch \(path): \(reason)")
        }
    }

    enum Notifications {
        static let modsFolderChangedTitle = String(localized: "Mods Folder Changed")
        static let modsFolderChangedBody = String(localized: "Seed Box refreshed the mod list.")
    }

    enum Audit {
        static let createdModsFolder = String(localized: "Created Mods folder.")
        static let selectedModsFolder = String(localized: "Selected Mods folder.")
    }
}
