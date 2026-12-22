import XCTest
@testable import SeedBox

/// People see why something they asked for failed. Nothing else interrupts them.
@MainActor
final class ActionNoticeTests: SeedBoxTestCase {
    func testTheSameFailureTwiceIsShownTwice() async throws {
        let viewModel = try await makeViewModelWithMods(["Alpha"])
        await viewModel.createModSet(named: "Favorites")
        XCTAssertNil(viewModel.state.pendingActionNotice)

        await viewModel.createModSet(named: "Favorites")
        let first = try XCTUnwrap(viewModel.state.pendingActionNotice)
        XCTAssertEqual(first.title, viewModel.state.activityStatus?.message)
        await viewModel.dismissActionNotice(first)
        XCTAssertNil(viewModel.state.pendingActionNotice)

        await viewModel.createModSet(named: "Favorites")
        let second = try XCTUnwrap(viewModel.state.pendingActionNotice)
        XCTAssertEqual(second.title, first.title)
        XCTAssertNotEqual(second.id, first.id)
    }

    func testShowingANoticeKeepsANewerOne() async throws {
        let viewModel = try await makeViewModelWithMods(["Alpha"])
        await viewModel.createModSet(named: "Favorites")
        await viewModel.createModSet(named: "Favorites")
        let older = try XCTUnwrap(viewModel.state.pendingActionNotice)
        await viewModel.createModSet(named: "Favorites")
        let newer = try XCTUnwrap(viewModel.state.pendingActionNotice)

        await viewModel.dismissActionNotice(older)

        XCTAssertEqual(viewModel.state.pendingActionNotice, newer)
    }

    func testANoticeWaitsForAnOpenAlertAndIsShownOnce() async throws {
        let viewModel = try await makeViewModelWithMods(["Alpha"])
        await viewModel.createModSet(named: "Favorites")
        await viewModel.createModSet(named: "Favorites")
        let first = try XCTUnwrap(viewModel.state.pendingActionNotice)
        var notices = NoticeTurn<ActionNotice>()

        XCTAssertNil(notices.next(first, isAlertOpen: true))
        XCTAssertEqual(notices.next(first, isAlertOpen: false), first)
        XCTAssertNil(notices.next(first, isAlertOpen: false), "It hasn't been cleared yet.")

        await viewModel.createModSet(named: "Favorites")
        let second = try XCTUnwrap(viewModel.state.pendingActionNotice)
        XCTAssertEqual(notices.next(second, isAlertOpen: false), second)
        XCTAssertNil(notices.next(nil, isAlertOpen: false))
    }

    func testChoosingAnotherFolderSaysWhatToChoose() async throws {
        let viewModel = try await makeViewModelWithMods(["Alpha"])

        await viewModel.chooseModsFolder(try makeDownloadsDirectory())

        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.title,
            AppStrings.Status.chooseFolderNamed(StardewInstall.modFolderName)
        )
    }

    func testAnActionThatNeedsTheModsFolderSaysSo() async throws {
        let viewModel = makeViewModel(
            for: try makeInstall(),
            defaults: try makeIsolatedUserDefaults()
        )

        await viewModel.createModSet(named: "Favorites")

        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.title,
            AppStrings.Status.chooseModsFolderBeforeManaging
        )
    }

    func testTurningOffSeveralModsNamesTheOneThatFailed() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        // Something else takes the name Bravo needs to be turned off.
        try Data().write(to: install.modDirectoryURL.appendingPathComponent(".Bravo"))

        await viewModel.setMods(viewModel.state.mods, enabled: false)

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": false, "Bravo": true])
        let notice = try XCTUnwrap(viewModel.state.pendingActionNotice)
        XCTAssertTrue(notice.title.contains("Bravo"), notice.title)
        XCTAssertFalse(notice.title.contains("Alpha"), notice.title)
    }

    func testAnOriginalFileThatCannotMoveToTheTrashIsReported() async throws {
        let install = try makeInstall()
        let sourceURL = try makeModPackage(name: "New Mod", in: makeDownloadsDirectory())
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        await addMods(from: [sourceURL], to: viewModel)
        let offer = try XCTUnwrap(viewModel.state.pendingSourceCleanupOffer)
        XCTAssertNil(viewModel.state.pendingActionNotice)
        try FileManager.default.removeItem(at: sourceURL)

        await viewModel.moveSourceFilesToTrash(for: offer)

        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.title,
            AppStrings.SourceCleanup.couldNotMoveOriginalFilesToTrash(count: 1)
        )
    }

    func testActionsThatWorkShowNothing() async throws {
        let viewModel = try await makeViewModelWithMods(["Alpha", "Bravo"])
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })

        await viewModel.setMod(alpha, enabled: false)
        await viewModel.createModSet(named: "Favorites")
        await viewModel.refresh()

        XCTAssertNil(viewModel.state.pendingActionNotice)
    }

    private func makeViewModelWithMods(_ names: [String]) async throws -> ModManagerViewModel {
        let install = try makeInstall()
        for name in names {
            try makeInstalledMod(name: name, in: install)
        }
        return await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
    }
}
