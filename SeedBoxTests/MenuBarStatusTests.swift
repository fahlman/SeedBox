import XCTest
@testable import SeedBox

final class MenuBarStatusTests: SeedBoxTestCase {
    func testReportsNoFolderAccess() throws {
        var state = try makeState(install: makeInstall())
        state.hasSavedFolderAccess = false
        let status = MenuBarStatus.make(from: state)
        XCTAssertEqual(status.folderProblem, AppStrings.MenuBar.noFolder)
        XCTAssertFalse(status.canManageMods)
        XCTAssertFalse(status.canOpenProblems)
        XCTAssertFalse(status.canOpenRestoreHistory)
    }

    func testReportsAMissingModsFolder() throws {
        let install = try makeInstall()
        try FileManager.default.removeItem(at: install.modDirectoryURL)

        let status = MenuBarStatus.make(from: makeState(install: install))

        XCTAssertEqual(status.folderProblem, AppStrings.Status.modsFolderMissingChooseAgain)
        XCTAssertFalse(status.canManageMods)
    }

    func testOffersTheSameActionsAsTheMainMenu() throws {
        var state = try makeState(install: makeInstall())
        for hasContent in [false, true] {
            if hasContent {
                state.archiveSummary.archivedModCount = 1
                state.dataStoreIssues = [DataStoreIssue(id: "test", title: "Test", detail: "Test")]
            }
            let status = MenuBarStatus.make(from: state)
            let mainWindow = ModManagerPresentationState(
                state: state,
                searchText: "",
                selectedModIDs: []
            )

            XCTAssertEqual(status.canOpenProblems, hasContent)
            XCTAssertEqual(status.canOpenProblems, mainWindow.canShowProblems)
            XCTAssertEqual(status.canOpenRestoreHistory, hasContent)
            XCTAssertEqual(status.canOpenRestoreHistory, mainWindow.canShowRestoreHistory)
        }
    }

    func testReportsSelectedSetAndZeroCountsForCleanState() throws {
        let set = ModSet(id: ModSetStore.defaultSetID, name: "Default", disabledFolderNames: [])
        let state = try makeState(install: makeInstall(), modSets: [set])

        let status = MenuBarStatus.make(from: state)

        XCTAssertTrue(status.canManageMods)
        XCTAssertNil(status.folderProblem)
        XCTAssertEqual(status.selectedSetName, "Default")
        XCTAssertEqual(status.warningsCount, 0)
        XCTAssertEqual(status.errorsCount, 0)
        XCTAssertEqual(status.updatesCount, 0)
        XCTAssertFalse(status.hasWarnings)
        XCTAssertFalse(status.hasErrors)
        XCTAssertFalse(status.hasLastSessionIssues)
    }

    func testUpdatesCountIsZeroWhenUpdateChecksAreOff() throws {
        let mod = makeMod(name: "Content Patcher", uniqueID: "Pathoschild.ContentPatcher")
        let update = ModAvailableUpdate(
            modID: "pathoschild.contentpatcher",
            displayName: "Content Patcher",
            installedVersion: "1.0.0",
            latestVersion: "2.0.0",
            downloadURL: nil
        )
        var state = try makeState(install: makeInstall(), mods: [mod])
        state.availableUpdates = [update]
        state.checksForModUpdates = false

        XCTAssertEqual(MenuBarStatus.make(from: state).updatesCount, 0)
    }
}
