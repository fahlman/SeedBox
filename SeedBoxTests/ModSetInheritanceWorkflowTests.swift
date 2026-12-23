import XCTest
@testable import SeedBox

/// End-to-end coverage for creating and applying an inheriting Mod Set through
/// the view model, exercising the base-set wiring (#37) and resolved apply
/// (#39) together.
@MainActor
final class ModSetInheritanceWorkflowTests: SeedBoxTestCase {
    func testCreateInheritingSetStoresDeltaAndAppliesResolvedState() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha")
        try makeInstalledMod(name: "Beta", in: install, folderName: "Beta")
        try makeInstalledMod(name: "Gamma", in: install, folderName: "Gamma")

        let viewModel = await makeReadyViewModel(for: install, defaults: defaults)

        // Create a standalone base set and have it disable Alpha.
        await viewModel.createModSet(named: "Base")
        let baseID = viewModel.state.selectedModSetID
        let alpha = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Alpha" })
        await viewModel.setMod(alpha, enabled: false)

        // Create a child inheriting from the base. It currently matches the
        // base, so its stored delta is empty.
        await viewModel.createModSet(named: "Child", parentID: baseID)
        let childID = viewModel.state.selectedModSetID
        XCTAssertNotEqual(childID, baseID)

        var storedChild = try reloadSet(id: childID, install: install, mods: viewModel.state.mods)
        XCTAssertEqual(storedChild.parentID, baseID)
        XCTAssertEqual(storedChild.disabledFolderNames, [])
        XCTAssertEqual(storedChild.enabledFolderNames, [])

        // Disabling Beta while the child is selected records an extra disable as
        // a delta on top of the inherited Alpha disable.
        let beta = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Beta" })
        await viewModel.setMod(beta, enabled: false)

        storedChild = try reloadSet(id: childID, install: install, mods: viewModel.state.mods)
        XCTAssertEqual(storedChild.parentID, baseID)
        XCTAssertEqual(storedChild.disabledFolderNames, ["Beta"])

        // Reverting Beta to the base (which leaves it enabled) drops the local
        // override, so the child once again matches the base.
        let disabledBeta = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Beta" })
        await viewModel.setMod(disabledBeta, enabled: true)
        storedChild = try reloadSet(id: childID, install: install, mods: viewModel.state.mods)
        XCTAssertEqual(storedChild.disabledFolderNames, [])
        XCTAssertEqual(storedChild.parentID, baseID)

        // Re-disable Beta so the apply assertion below exercises an override.
        let enabledBeta = try XCTUnwrap(viewModel.state.mods.first { $0.displayName == "Beta" })
        await viewModel.setMod(enabledBeta, enabled: false)

        // Applying the child resolves the chain: Alpha (inherited) and Beta
        // (own) are disabled, Gamma stays enabled.
        await viewModel.selectModSet(id: baseID)
        await viewModel.selectModSet(id: childID)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), [
            "Alpha": false,
            "Beta": false,
            "Gamma": true
        ])
    }

    func testEditingBaseKeepsModsAndRecordsTheChange() async throws {
        let install = try makeInstall()
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        let (oldBase, newBase, child) = try await makeBasesAndChild(
            in: install,
            viewModel: viewModel
        )
        let statesBefore = modEnabledStates(in: viewModel.state.mods)

        let didEdit = await viewModel.updateModSet(
            id: child.id,
            to: ModSetDetails(name: "Renamed Child", parentID: newBase.id),
            ifCurrently: child.details
        )

        XCTAssertTrue(didEdit)
        let stored = try reloadSet(id: child.id, install: install, mods: viewModel.state.mods)
        XCTAssertEqual(stored.name, "Renamed Child")
        XCTAssertEqual(stored.parentID, newBase.id)
        XCTAssertEqual(stored.disabledFolderNames, ["Alpha"])
        XCTAssertEqual(stored.enabledFolderNames, ["Beta"])

        // The applied set still matches the Mods folder, and applying it again
        // from another set gives the same mods.
        XCTAssertEqual(viewModel.state.appliedModSetID, child.id)
        XCTAssertEqual(modEnabledStates(in: try ModLibrary.scan(install: install)), statesBefore)
        await viewModel.selectModSet(id: ModSetStore.allSetID)
        await viewModel.selectModSet(id: child.id)
        XCTAssertEqual(modEnabledStates(in: viewModel.state.mods), statesBefore)

        let entries = try AuditLogStore.loadEntries(from: install.auditLogURL)
        XCTAssertEqual(entries.filter { $0.action == .modSetRenamed }.count, 1)
        let baseEntry = try XCTUnwrap(entries.first { $0.action == .modSetBaseChanged })
        XCTAssertEqual(baseEntry.details["old_base_set_id"], oldBase.id)
        XCTAssertEqual(baseEntry.details["new_base_set_id"], newBase.id)
    }

    func testEditingRefusesABaseThatInheritsFromTheSet() async throws {
        let install = try makeInstall()
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        let (oldBase, _, child) = try await makeBasesAndChild(
            in: install,
            viewModel: viewModel
        )

        for unusableID in [child.id, oldBase.id, "no-such-set"] {
            let didEdit = await viewModel.updateModSet(
                id: oldBase.id,
                to: ModSetDetails(name: oldBase.name, parentID: unusableID)
            )

            XCTAssertFalse(didEdit, unusableID)
            XCTAssertEqual(viewModel.state.statusLineSeverity, .error, unusableID)
            let stored = try reloadSet(
                id: oldBase.id,
                install: install,
                mods: viewModel.state.mods
            )
            XCTAssertNil(stored.parentID, unusableID)
        }
    }

    func testDuplicatingWithoutABaseKeepsModsTheBaseTurnedOff() async throws {
        let install = try makeInstall()
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        let (_, _, child) = try await makeBasesAndChild(in: install, viewModel: viewModel)
        XCTAssertEqual(child.disabledFolderNames, [], "Alpha is off only through the base.")

        let duplicate = await viewModel.duplicateSelectedModSet(named: "Copy", parentID: nil)

        let copy = try XCTUnwrap(duplicate)
        XCTAssertNil(copy.parentID)
        XCTAssertEqual(copy.disabledFolderNames, ["Alpha"])
    }

    /// Makes a base that turns Alpha off, another that turns Beta off, and an
    /// applied child of the first with no choices of its own.
    private func makeBasesAndChild(
        in install: StardewInstall,
        viewModel: ModManagerViewModel
    ) async throws -> (oldBase: ModSet, newBase: ModSet, child: ModSet) {
        try makeInstalledMod(name: "Alpha", in: install, folderName: "Alpha")
        try makeInstalledMod(name: "Beta", in: install, folderName: "Beta")
        try ModSetStore.saveSet(
            ModSet(id: "old-base", name: "Old Base", disabledFolderNames: ["Alpha"]),
            install: install
        )
        try ModSetStore.saveSet(
            ModSet(id: "new-base", name: "New Base", disabledFolderNames: ["Beta"]),
            install: install
        )
        try ModSetStore.saveSet(
            ModSet(id: "child", name: "Child", disabledFolderNames: [], parentID: "old-base"),
            install: install
        )
        await viewModel.refresh()
        await viewModel.selectModSet(id: "child")

        func modSet(_ id: String) throws -> ModSet {
            try XCTUnwrap(viewModel.state.modSets.first { $0.id == id })
        }
        return try (modSet("old-base"), modSet("new-base"), modSet("child"))
    }

    private func reloadSet(
        id: String,
        install: StardewInstall,
        mods: [ModInfo]
    ) throws -> ModSet {
        let sets = try ModSetStore.loadSets(install: install, currentMods: mods)
        return try XCTUnwrap(sets.first { $0.id == id })
    }
}
