import Synchronization
import XCTest
@testable import SeedBox

final class ModBisectionTests: XCTestCase {
    func testStartRequiresAtLeastTwoMods() {
        XCTAssertNil(ModBisection.start(enabledTokens: [], disabledTokens: []))
        XCTAssertNil(ModBisection.start(enabledTokens: ["alpha"], disabledTokens: []))
        XCTAssertNotNil(ModBisection.start(enabledTokens: ["alpha", "beta"], disabledTokens: []))
    }

    func testStartSplitsCandidatesInHalf() throws {
        let session = try XCTUnwrap(
            ModBisection.start(enabledTokens: ["delta", "alpha", "charlie", "bravo"], disabledTokens: [])
        )

        XCTAssertEqual(session.candidateTokens, ["alpha", "bravo", "charlie", "delta"])
        XCTAssertEqual(session.testingTokens, ["alpha", "bravo"])
        XCTAssertEqual(session.step, 1)
    }

    func testNarrowingFollowsTheProblem() throws {
        let session = try XCTUnwrap(
            ModBisection.start(enabledTokens: ["alpha", "bravo", "charlie", "delta"], disabledTokens: [])
        )

        guard case .continuing(let narrowed) = ModBisection.narrowed(session, problemOccurred: true) else {
            return XCTFail("Expected the search to continue.")
        }
        XCTAssertEqual(narrowed.candidateTokens, ["alpha", "bravo"])
        XCTAssertEqual(narrowed.testingTokens, ["alpha"])
        XCTAssertEqual(narrowed.step, 2)

        guard case .identified(let token) = ModBisection.narrowed(narrowed, problemOccurred: false) else {
            return XCTFail("Expected an identification.")
        }
        XCTAssertEqual(token, "bravo")
    }

    func testClearedWhenProblemGoneWithEverySuspectDisabled() throws {
        var session = try XCTUnwrap(ModBisection.start(enabledTokens: ["alpha", "bravo"], disabledTokens: []))
        session.testingTokens = ["alpha", "bravo"]

        XCTAssertEqual(ModBisection.narrowed(session, problemOccurred: false), .cleared)
    }

    func testNarrowedToGroupWhenSuspectsCannotBeSeparated() throws {
        var session = try XCTUnwrap(ModBisection.start(enabledTokens: ["framework", "pack"], disabledTokens: []))
        // Dependency closure forced both suspects into the same test.
        session.testingTokens = ["framework", "pack"]

        XCTAssertEqual(
            ModBisection.narrowed(session, problemOccurred: true),
            .narrowedTo(["framework", "pack"])
        )
    }

    func testPresentationExplainsCurrentTestWithModNames() {
        let session = ModBisectionSession(
            originalEnabledTokens: ["alpha", "bravo", "charlie", "delta"],
            originalDisabledTokens: [],
            candidateTokens: ["alpha", "bravo"],
            testingTokens: ["alpha"],
            step: 2
        )

        let presentation = ModBisectionPresentation(
            session: session,
            mods: [
                makeMod(name: "Alpha", folderName: "Alpha"),
                makeMod(name: "Bravo", folderName: "Bravo"),
                makeMod(name: "Charlie", folderName: "Charlie"),
                makeMod(name: "Delta", folderName: "Delta")
            ]
        )

        XCTAssertTrue(presentation.stepSummary.contains("Step 2"))
        XCTAssertEqual(presentation.enabledForTestNames, ["Alpha"])
        XCTAssertEqual(presentation.disabledForTestNames, ["Bravo", "Charlie", "Delta"])
        XCTAssertEqual(presentation.remainingSuspectNames, ["Alpha", "Bravo"])
        XCTAssertTrue(presentation.nextAction.contains("Launch Stardew Valley"))
        XCTAssertTrue(presentation.endingExplanation.contains("left disabled"))
        XCTAssertTrue(presentation.safetyNote.contains("restores your original"))
    }

    func testPresentationFallsBackToTokenForMissingModName() {
        let session = ModBisectionSession(
            originalEnabledTokens: ["alpha", "missing"],
            originalDisabledTokens: [],
            candidateTokens: ["alpha", "missing"],
            testingTokens: ["missing"],
            step: 1
        )

        let presentation = ModBisectionPresentation(
            session: session,
            mods: [
                makeMod(name: "Alpha", folderName: "Alpha")
            ]
        )

        XCTAssertEqual(presentation.enabledForTestNames, ["missing"])
        XCTAssertEqual(presentation.disabledForTestNames, ["Alpha"])
        XCTAssertEqual(presentation.remainingSuspectNames, ["Alpha", "missing"])
    }

    /// Someone can add a new copy of a mod while a test has the old one off.
    func testPresentationNamesAModThatHasTwoCopies() {
        let session = ModBisectionSession(
            originalEnabledTokens: ["alpha", "bravo"],
            originalDisabledTokens: [],
            candidateTokens: ["alpha", "bravo"],
            testingTokens: ["alpha"],
            step: 1
        )

        let presentation = ModBisectionPresentation(
            session: session,
            mods: [
                makeMod(name: "Alpha", folderName: "Alpha"),
                makeMod(name: "Bravo", folderName: ".Bravo"),
                makeMod(name: "Bravo", folderName: "Bravo")
            ]
        )

        XCTAssertEqual(presentation.enabledForTestNames, ["Alpha"])
        XCTAssertEqual(presentation.disabledForTestNames, ["Bravo"])
    }

    private func makeMod(name: String, folderName: String) -> ModInfo {
        ModInfo(
            folderName: folderName,
            url: URL(fileURLWithPath: "/tmp/\(folderName)", isDirectory: true),
            isEnabled: true,
            manifest: ModManifest(
                name: name,
                author: "Test Author",
                version: "1.0.0",
                description: nil,
                uniqueID: "Test.\(folderName)",
                entryDll: nil,
                minimumApiVersion: nil,
                updateKeys: nil,
                contentPackFor: nil,
                dependencies: nil
            )
        )
    }
}

@MainActor
final class ModBisectionWorkflowTests: SeedBoxTestCase {
    func testFullSearchIdentifiesCulpritAndRestoresOtherMods() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let modNames = ["Alpha", "Bravo", "Charlie", "Delta"]
        for modName in modNames {
            let modURL = install.modDirectoryURL.appendingPathComponent(modName)
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: modName, to: modURL)
        }

        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        XCTAssertEqual(session.testingTokens, ["alpha", "bravo"])
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": true, "Charlie": false, "Delta": false
        ])

        // Problem persists with only Alpha+Bravo: suspect those, test Alpha alone.
        await viewModel.recordBisectionResult(problemOccurred: true)
        XCTAssertEqual(viewModel.state.bisectionSession?.testingTokens, ["alpha"])
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": false, "Charlie": false, "Delta": false
        ])

        // Problem gone with Alpha alone: Bravo is the culprit.
        await viewModel.recordBisectionResult(problemOccurred: false)

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": false, "Charlie": true, "Delta": true
        ])
        let notice = try XCTUnwrap(viewModel.state.pendingActionNotice)
        XCTAssertEqual(notice.title, AppStrings.Bisection.title)
        XCTAssertEqual(notice.detail, AppStrings.Status.bisectionIdentified("Bravo"))
        let auditEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(auditEntry.action, .problemSearch)
        XCTAssertEqual(auditEntry.details["event"], "finished")
    }

    func testTestConfigurationsCarryRequiredDependencies() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()

        let packURL = install.modDirectoryURL.appendingPathComponent("APack")
        try FileManager.default.createDirectory(at: packURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "A Pack",
            to: packURL,
            uniqueID: "Test.APack",
            dependencies: [("Test.ZFramework", true)]
        )
        for modName in ["BMod", "CMod", "ZFramework"] {
            let modURL = install.modDirectoryURL.appendingPathComponent(modName)
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: modName, to: modURL, uniqueID: "Test.\(modName)")
        }

        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        await viewModel.startBisection()

        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        XCTAssertEqual(session.testingTokens, ["apack", "bmod", "zframework"])
        let enabledStates = modEnabledStates(in: viewModel.state.mods)
        XCTAssertEqual(enabledStates["ZFramework"], true, "The pack's framework must load with it.")
        XCTAssertEqual(enabledStates["CMod"], false)
    }

    func testATestBringsInTheCopyOfARequiredModThatWasInUse() async throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "A Pack",
            in: install,
            dependencies: [("Test.Library", true)]
        )
        try makeInstalledMod(name: "B Mod", in: install)
        try makeInstalledMod(name: "C Mod", in: install)
        // The copy that is off comes first in the list.
        try makeInstalledMod(
            name: "Library 1",
            in: install,
            enabled: false,
            version: "1.0.0",
            uniqueID: "Test.Library"
        )
        try makeInstalledMod(
            name: "Library 2",
            in: install,
            version: "2.0.0",
            uniqueID: "Test.Library"
        )
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())

        await viewModel.startBisection()

        XCTAssertNotNil(viewModel.state.bisectionSession)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "A Pack": true, "B Mod": true, "C Mod": false, "Library 1": false, "Library 2": true
        ])

        await viewModel.cancelBisection()

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "A Pack": true, "B Mod": true, "C Mod": true, "Library 1": false, "Library 2": true
        ])
    }

    func testCancelRestoresOriginalStates() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        for modName in ["Alpha", "Bravo", "Charlie"] {
            let modURL = install.modDirectoryURL.appendingPathComponent(modName)
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: modName, to: modURL)
        }

        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        let charlie = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Charlie" })
        await viewModel.setMod(charlie, enabled: false)

        await viewModel.startBisection()
        XCTAssertNotNil(viewModel.state.bisectionSession)

        await viewModel.cancelBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertNil(viewModel.state.pendingActionNotice)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": true, "Charlie": false
        ])
    }

    func testSearchKeepsTheActiveSetAndLeavesNewModsAlone() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        for modName in ["Alpha", "Bravo", "Charlie"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.createModSet(named: "Favorites")
        let charlie = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Charlie" })
        await viewModel.setMod(charlie, enabled: false)
        await viewModel.startBisection()
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": false, "Charlie": false
        ])

        // Mods can still arrive while the game is being tested.
        try makeInstalledMod(name: "Delta", in: install)
        await viewModel.refresh()

        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.disabledFolderNames,
            ["Charlie"]
        )

        await viewModel.recordBisectionResult(problemOccurred: true)

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": false, "Bravo": true, "Charlie": false, "Delta": true
        ])
        XCTAssertEqual(
            viewModel.state.modSetSelection.selectedSet?.disabledFolderNames,
            ["Charlie"]
        )
    }

    /// The search is the only record of which mods were on. Without a list of the
    /// mods, ending it would turn none back on.
    func testASearchWaitsUntilTheModsCanBeRead() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo", "Charlie", "Delta"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        try setPermissions(0o000)
        defer {
            try? setPermissions(0o755)
        }
        await viewModel.refreshAfterActivation()
        XCTAssertFalse(viewModel.state.hasLoadedMods)

        await viewModel.recordBisectionResult(problemOccurred: true)
        XCTAssertEqual(viewModel.state.bisectionSession, session)
        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
        await viewModel.cancelBisection()
        XCTAssertEqual(viewModel.state.bisectionSession, session)

        try setPermissions(0o755)
        await viewModel.cancelBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": true, "Charlie": true, "Delta": true
        ])
    }

    func testCancelCanBeTriedAgainWhenModsCannotBeRestored() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)

        // Something else takes the name Bravo needs to be turned back on.
        let blockingURL = install.modDirectoryURL.appendingPathComponent("Bravo")
        try Data().write(to: blockingURL)
        await viewModel.cancelBisection()

        XCTAssertEqual(viewModel.state.bisectionSession, session)
        XCTAssertNotNil(viewModel.state.pendingActionNotice)

        try FileManager.default.removeItem(at: blockingURL)
        await viewModel.cancelBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": true
        ])
    }

    func testChoosingAnotherFolderPutsTheModsBackFirst() async throws {
        let install = try makeInstall()
        let otherInstall = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
            try makeInstalledMod(name: modName, in: otherInstall, enabled: false)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()

        await viewModel.chooseModsFolder(otherInstall.modDirectoryURL)

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.detail,
            AppStrings.Status.bisectionCancelled
        )
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": false, "Bravo": false])
        XCTAssertEqual(
            modEnabledStates(in: try ModLibrary.scan(install: install)),
            ["Alpha": true, "Bravo": true]
        )
    }

    func testASearchGoesOnInAFolderThatWasMoved() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        XCTAssertEqual(viewModel.state.bisectionSession, session)

        let movedURL = temporaryDirectory.appendingPathComponent("Moved Game/Mods", isDirectory: true)
        try FileManager.default.createDirectory(
            at: movedURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.moveItem(at: install.modDirectoryURL, to: movedURL)
        await viewModel.chooseModsFolder(movedURL)
        XCTAssertEqual(viewModel.state.bisectionSession, session)
        await viewModel.cancelBisection()

        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": true, "Bravo": true])
    }

    func testASearchGoesOnInACopyOfItsFolder() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        try makeInstalledMod(name: "Charlie", in: install, enabled: false)
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let copyURL = temporaryDirectory.appendingPathComponent("Copied Game/Mods", isDirectory: true)
        try FileManager.default.createDirectory(
            at: copyURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: install.modDirectoryURL, to: copyURL)
        try FileManager.default.removeItem(at: install.modDirectoryURL)

        await viewModel.chooseModsFolder(copyURL)
        XCTAssertNotNil(viewModel.state.bisectionSession)
        await viewModel.cancelBisection()

        XCTAssertEqual(
            modEnabledStates(in: viewModel.state.mods),
            ["Alpha": true, "Bravo": true, "Charlie": false]
        )
    }

    func testASearchGoesOnInACopyWithANewerCopyOfAModThatWasOff() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        try makeInstalledMod(name: "Charlie", in: install, enabled: false, version: "1.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        try makeInstalledMod(name: "Charlie", in: install, version: "2.0.0")
        await viewModel.refresh()
        let copyURL = temporaryDirectory.appendingPathComponent("Copied Game/Mods", isDirectory: true)
        try FileManager.default.createDirectory(
            at: copyURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: install.modDirectoryURL, to: copyURL)
        try FileManager.default.removeItem(at: install.modDirectoryURL)

        await viewModel.chooseModsFolder(copyURL)

        XCTAssertNotNil(viewModel.state.bisectionSession)
    }

    func testASearchThatGoesOnInACopyPutsTheOriginalBack() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let copyURL = temporaryDirectory.appendingPathComponent("Copied Game/Mods", isDirectory: true)
        try FileManager.default.createDirectory(
            at: copyURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: install.modDirectoryURL, to: copyURL)

        await viewModel.chooseModsFolder(copyURL)
        XCTAssertNotNil(viewModel.state.bisectionSession)
        XCTAssertNil(viewModel.state.pendingActionNotice)
        XCTAssertFalse(viewModel.state.auditTrail.recentEntries.contains { $0.details["event"] == "finished" })

        // The original is no longer as the test left it, so the search ends.
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        XCTAssertNil(viewModel.state.bisectionSession)
        for folderURL in [install.modDirectoryURL, copyURL] {
            let mods = try ModLibrary.scan(install: makeInstall(modsDirectory: folderURL))
            XCTAssertEqual(modEnabledStates(in: mods), ["Alpha": true, "Bravo": true])
        }
    }

    func testAnotherFolderIsNotChosenWhileTheModsCannotBePutBack() async throws {
        let install = try makeInstall()
        let otherInstall = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
            try makeInstalledMod(name: modName, in: otherInstall, enabled: false)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        let modsDirectoryPath = viewModel.state.modsDirectoryPath
        try Data().write(to: install.modDirectoryURL.appendingPathComponent("Bravo"))

        await viewModel.chooseModsFolder(otherInstall.modDirectoryURL)

        XCTAssertEqual(viewModel.state.bisectionSession, session)
        XCTAssertEqual(viewModel.state.modsDirectoryPath, modsDirectoryPath)
        XCTAssertEqual(
            modEnabledStates(in: try ModLibrary.scan(install: otherInstall)),
            ["Alpha": false, "Bravo": false]
        )
    }

    func testASearchLeavesAnotherFolderAloneWhenItsOwnIsUnreachable() async throws {
        let install = try makeInstall()
        let otherInstall = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
            try makeInstalledMod(name: modName, in: otherInstall, enabled: false)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        try FileManager.default.moveItem(
            at: install.modDirectoryURL,
            to: temporaryDirectory.appendingPathComponent("Unplugged", isDirectory: true)
        )

        await viewModel.chooseModsFolder(otherInstall.modDirectoryURL)

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.detail,
            AppStrings.Status.bisectionFolderUnreachable
        )
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": false, "Bravo": false])
    }

    /// Otherwise nothing but repairing the folder in Finder would help.
    func testASearchEndsWhenItsFolderCannotBeRead() async throws {
        let install = try makeInstall()
        let otherInstall = makeInstall(
            modsDirectory: temporaryDirectory.appendingPathComponent("Other Game/Mods", isDirectory: true)
        )
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
            try makeInstalledMod(name: modName, in: otherInstall, enabled: false)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        func setPermissions(_ permissions: Int) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: install.modDirectoryURL.path
            )
        }
        try setPermissions(0o000)
        defer {
            try? setPermissions(0o755)
        }

        await viewModel.chooseModsFolder(otherInstall.modDirectoryURL)

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            viewModel.state.pendingActionNotice?.detail,
            AppStrings.Status.bisectionFolderUnreachable
        )
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), ["Alpha": false, "Bravo": false])
    }

    func testSearchDoesNotStartWhenAModHasACopyThatIsOff() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        // The first test would leave Alpha on, so only a later one would fail.
        try makeInstalledMod(name: "Alpha", in: install, version: "2.0.0")
        try makeInstalledMod(name: "Alpha", in: install, enabled: false, version: "1.0.0")
        try makeInstalledMod(name: "Bravo", in: install)
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        await viewModel.startBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            AppStrings.Status.couldNotUpdateBisection(
                AppStrings.Errors.hasEnabledAndDisabledCopies(folderName: "Alpha")
            )
        )
        XCTAssertEqual(
            Set(viewModel.state.mods.map(\.folderName)),
            ["Alpha", ".Alpha", "Bravo"]
        )
    }

    func testCancelWorksAfterANewerCopyOfAModArrives() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install)
        try makeInstalledMod(name: "Bravo", in: install, version: "1.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        await viewModel.startBisection()
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": true, "Bravo": false
        ])

        // Finder hides the copy that is off, so this looks like a new mod there.
        try makeInstalledMod(name: "Bravo", in: install, version: "2.0.0")
        await viewModel.refresh()
        await viewModel.cancelBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            Set(viewModel.state.mods.map(\.folderName)),
            ["Alpha", "Bravo", ".Bravo"]
        )
        XCTAssertEqual(viewModel.state.duplicateGroups.count, 1)
    }

    func testCancelLeavesANewerCopyOfAModThatWasOffAlone() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        try makeInstalledMod(name: "Charlie", in: install, enabled: false, version: "1.0.0")
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        try makeInstalledMod(name: "Charlie", in: install, version: "2.0.0")
        await viewModel.refresh()

        await viewModel.cancelBisection()

        XCTAssertNil(viewModel.state.bisectionSession)
        XCTAssertEqual(
            Set(viewModel.state.mods.map(\.folderName)),
            ["Alpha", "Bravo", "Charlie", ".Charlie"]
        )
    }

    /// Until the new folder can be used, the mods are still where the search has them.
    func testASearchGoesOnWhenTheNewFolderCannotBeUsed() async throws {
        let install = try makeInstall()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: try makeIsolatedUserDefaults())
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)
        let enabledStates = modEnabledStates(in: viewModel.state.mods)

        await viewModel.chooseModsFolder(
            temporaryDirectory.appendingPathComponent("Deleted Game/Mods", isDirectory: true)
        )

        XCTAssertEqual(viewModel.state.bisectionSession, session)
        XCTAssertEqual(viewModel.state.modsDirectoryPath, install.modDirectoryURL.path)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), enabledStates)
        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
    }

    /// The search is the only record of which mods were on, so quitting while
    /// Seed Box reads the folder again must not lose it.
    func testTheSearchIsSavedAsSoonAsModsAreTurnedOff() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        for modName in ["Alpha", "Bravo"] {
            try makeInstalledMod(name: modName, in: install)
        }
        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)
        let auditLogBefore = try? Data(contentsOf: install.auditLogURL)
        let firstSave = FirstSavedSearch(
            turnedOffModURL: install.modDirectoryURL.appendingPathComponent(".Bravo"),
            auditLogURL: install.auditLogURL
        )
        defaults.addObserver(firstSave, forKeyPath: "bisectionSession", options: .new, context: nil)
        defer {
            defaults.removeObserver(firstSave, forKeyPath: "bisectionSession")
        }

        await viewModel.startBisection()

        let moment = try XCTUnwrap(firstSave.moment)
        XCTAssertTrue(moment.modWasTurnedOff)
        XCTAssertEqual(moment.auditLog, auditLogBefore, "Only the last step adds an entry.")
        XCTAssertNotEqual(try? Data(contentsOf: install.auditLogURL), auditLogBefore)
    }

    func testSessionSurvivesRelaunch() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        for modName in ["Alpha", "Bravo", "Charlie", "Delta"] {
            let modURL = install.modDirectoryURL.appendingPathComponent(modName)
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: modName, to: modURL)
        }

        let viewModel = makeViewModel(for: install, defaults: defaults)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.startBisection()
        let session = try XCTUnwrap(viewModel.state.bisectionSession)

        let relaunchedViewModel = makeViewModel(for: install, defaults: defaults)
        await relaunchedViewModel.refresh()

        XCTAssertEqual(relaunchedViewModel.state.bisectionSession, session)
    }
}

/// Looks at the disk at the moment a problem search is first saved.
private final class FirstSavedSearch: NSObject, Sendable {
    struct Moment: Sendable {
        let modWasTurnedOff: Bool
        let auditLog: Data?
    }

    private let turnedOffModURL: URL
    private let auditLogURL: URL
    private let firstMoment = Mutex<Moment?>(nil)

    var moment: Moment? {
        firstMoment.withLock { $0 }
    }

    init(turnedOffModURL: URL, auditLogURL: URL) {
        self.turnedOffModURL = turnedOffModURL
        self.auditLogURL = auditLogURL
    }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard change?[.newKey] is Data else {
            return
        }
        let moment = Moment(
            modWasTurnedOff: FileManager.default.fileExists(atPath: turnedOffModURL.path),
            auditLog: try? Data(contentsOf: auditLogURL)
        )
        firstMoment.withLock { $0 = $0 ?? moment }
    }
}
