import XCTest
@testable import SeedBox

final class ModDependencyGraphTests: SeedBoxTestCase {
    func testEnablingRepairsTheWholeChain() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: false)
        let mods = try ModLibrary.scan(install: install)
        let pack = try XCTUnwrap(mods.first { $0.displayName == "Pack" })
        let graph = ModDependencyGraph(mods: mods)

        XCTAssertEqual(graph.requiredIssuesIfEnabled([pack]).map(\.displayName), ["Library", "Core"])

        let confirmation = try XCTUnwrap(
            ModDependencyConfirmationFactory.enabling([pack], dependencyGraph: graph)
        )
        guard case .setMods(let repairMods, enabled: true) = confirmation.repairAction else {
            return XCTFail("Expected an offer to turn on every required mod.")
        }
        XCTAssertEqual(repairMods.map(\.displayName), ["Core", "Library", "Pack"])
    }

    func testEnablingOffersNoRepairWhenTheChainCannotBeCompleted() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "Library",
            in: install,
            enabled: false,
            uniqueID: "Test.Library",
            dependencies: [("Test.NotInstalled", true)]
        )
        try makeInstalledMod(
            name: "Pack",
            in: install,
            enabled: false,
            uniqueID: "Test.Pack",
            dependencies: [("Test.Library", true)]
        )
        let mods = try ModLibrary.scan(install: install)
        let pack = try XCTUnwrap(mods.first { $0.displayName == "Pack" })
        let graph = ModDependencyGraph(mods: mods)

        XCTAssertEqual(graph.requiredIssuesIfEnabled([pack]).map(\.problem), [.disabled, .missing])
        let confirmation = try XCTUnwrap(
            ModDependencyConfirmationFactory.enabling([pack], dependencyGraph: graph)
        )
        XCTAssertNil(confirmation.repairAction)
        XCTAssertEqual(
            confirmation.message,
            """
            Pack can't load without the mods it requires. Would you like to enable it anyway?

            Library is disabled
            Test.NotInstalled is not installed
            """
        )
    }

    func testDisablingIncludesModsThatNeedItThroughAnother() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: true)
        let mods = try ModLibrary.scan(install: install)
        let core = try XCTUnwrap(mods.first { $0.displayName == "Core" })

        XCTAssertEqual(
            ModDependencyGraph(mods: mods).enabledDependentsIfDisabled([core]).map(\.displayName),
            ["Library", "Pack"]
        )
    }

    func testSeveralModsAreAskedAboutTogether() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: false)
        let mods = try ModLibrary.scan(install: install)
        let graph = ModDependencyGraph(mods: mods)
        let packAndLibrary = mods.filter { $0.displayName != "Core" }

        XCTAssertNil(ModDependencyConfirmationFactory.enabling(mods, dependencyGraph: graph))
        let confirmation = try XCTUnwrap(
            ModDependencyConfirmationFactory.enabling(packAndLibrary, dependencyGraph: graph)
        )
        XCTAssertTrue(confirmation.message.hasSuffix("\n\nCore is disabled"))
        guard case .setMods(let repairMods, enabled: true) = confirmation.repairAction else {
            return XCTFail("Expected an offer to enable every required mod.")
        }
        XCTAssertEqual(Set(repairMods.map(\.displayName)), ["Core", "Library", "Pack"])
    }

    func testDisablingSeveralModsNamesOnlyTheOtherModsThatNeedThem() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: true)
        let mods = try ModLibrary.scan(install: install)
        let graph = ModDependencyGraph(mods: mods)

        XCTAssertNil(ModDependencyConfirmationFactory.disabling(mods, dependencyGraph: graph))
        XCTAssertEqual(
            graph.enabledDependentsIfDisabled(mods.filter { $0.displayName != "Pack" })
                .map(\.displayName),
            ["Pack"]
        )
    }

    func testModsThatRequireEachOtherDoNotLoop() throws {
        let install = try makeInstall()
        try makeInstalledMod(
            name: "First",
            in: install,
            enabled: false,
            uniqueID: "Test.First",
            dependencies: [("Test.Second", true)]
        )
        try makeInstalledMod(
            name: "Second",
            in: install,
            enabled: false,
            uniqueID: "Test.Second",
            dependencies: [("Test.First", true)]
        )
        let mods = try ModLibrary.scan(install: install)
        let first = try XCTUnwrap(mods.first { $0.displayName == "First" })

        XCTAssertEqual(
            ModDependencyGraph(mods: mods).requiredIssuesIfEnabled([first]).map(\.displayName),
            ["Second"]
        )
    }

    func testACopyThatIsOffDoesNotHideTheOneThatIsOn() throws {
        let install = try makeInstall()
        for (folderName, enabled) in [("A Library", false), ("B Library", true), ("C Library", false)] {
            try makeInstalledMod(
                name: "Library",
                in: install,
                folderName: folderName,
                enabled: enabled,
                uniqueID: "Test.Library"
            )
        }
        try makeInstalledMod(
            name: "Pack",
            in: install,
            uniqueID: "Test.Pack",
            dependencies: [("Test.Library", true)]
        )
        let mods = try ModLibrary.scan(install: install)
        let pack = try XCTUnwrap(mods.first { $0.displayName == "Pack" })
        let graph = ModDependencyGraph(mods: mods)

        XCTAssertFalse(pack.hasMissingRequiredDependencies)
        XCTAssertEqual(graph.dependencyStatuses(for: pack).map(\.problem), [nil])

        let copies = mods.filter { $0.displayName == "Library" }
        let enabledCopy = try XCTUnwrap(copies.first(where: \.isEnabled))
        let reversedGraph = ModDependencyGraph(mods: mods.reversed())
        XCTAssertEqual(
            reversedGraph.dependencyStatuses(for: pack).map(\.matchedModID),
            [enabledCopy.id]
        )
    }

    func testEnablingOffersTheCopyThatIsNewEnough() throws {
        let install = try makeInstall()
        for (folderName, version) in [("A Library", "1.0.0"), ("B Library", "2.0.0"), ("C Library", "1.5.0")] {
            try makeInstalledMod(
                name: "Library",
                in: install,
                folderName: folderName,
                enabled: false,
                version: version,
                uniqueID: "Test.Library"
            )
        }
        try writeManifest(
            name: "Pack",
            to: makeInstalledMod(name: "Pack", in: install, enabled: false),
            uniqueID: "Test.Pack",
            dependencies: [("Test.Library", true)],
            dependencyMinimumVersions: ["Test.Library": "2.0.0"]
        )
        let mods = try ModLibrary.scan(install: install)
        let pack = try XCTUnwrap(mods.first { $0.displayName == "Pack" })

        let confirmation = try XCTUnwrap(
            ModDependencyConfirmationFactory.enabling(
                [pack],
                dependencyGraph: ModDependencyGraph(mods: mods)
            )
        )
        guard case .setMods(let repairMods, enabled: true) = confirmation.repairAction else {
            return XCTFail("Expected an offer to turn on the required mod.")
        }
        XCTAssertEqual(repairMods.map(\.enabledFolderName), ["B Library", "Pack"])
    }

    /// Pack requires Library, which requires Core.
    private func makeChain(in install: StardewInstall, enabled: Bool) throws {
        try makeInstalledMod(name: "Core", in: install, enabled: enabled, uniqueID: "Test.Core")
        try makeInstalledMod(
            name: "Library",
            in: install,
            enabled: enabled,
            uniqueID: "Test.Library",
            dependencies: [("Test.Core", true)]
        )
        try makeInstalledMod(
            name: "Pack",
            in: install,
            enabled: enabled,
            uniqueID: "Test.Pack",
            dependencies: [("Test.Library", true)]
        )
    }
}
