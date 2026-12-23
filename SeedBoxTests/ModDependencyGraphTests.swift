import XCTest
@testable import SeedBox

final class ModDependencyGraphTests: SeedBoxTestCase {
    func testEnablingRepairsTheWholeChain() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: false)
        let mods = try ModLibrary.scan(install: install)
        let pack = try XCTUnwrap(mods.first { $0.displayName == "Pack" })
        let graph = ModDependencyGraph(mods: mods)

        XCTAssertEqual(graph.requiredIssuesIfEnabled(pack).map(\.displayName), ["Library", "Core"])

        let confirmation = try XCTUnwrap(
            ModDependencyConfirmationFactory.enabling(mod: pack, dependencyGraph: graph)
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

        XCTAssertEqual(graph.requiredIssuesIfEnabled(pack).map(\.problem), [.disabled, .missing])
        XCTAssertNil(
            ModDependencyConfirmationFactory.enabling(mod: pack, dependencyGraph: graph)?.repairAction
        )
    }

    func testDisablingIncludesModsThatNeedItThroughAnother() throws {
        let install = try makeInstall()
        try makeChain(in: install, enabled: true)
        let mods = try ModLibrary.scan(install: install)
        let core = try XCTUnwrap(mods.first { $0.displayName == "Core" })

        XCTAssertEqual(
            ModDependencyGraph(mods: mods).enabledDependentsIfDisabled(core).map(\.displayName),
            ["Library", "Pack"]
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
            ModDependencyGraph(mods: mods).requiredIssuesIfEnabled(first).map(\.displayName),
            ["Second"]
        )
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
