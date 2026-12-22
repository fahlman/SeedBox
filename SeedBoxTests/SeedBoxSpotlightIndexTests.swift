import CoreSpotlight
import XCTest
@testable import SeedBox

@MainActor
final class SeedBoxSpotlightIndexTests: SeedBoxTestCase {
    func testRendersEntitiesAsSearchableItems() throws {
        let entity = SeedBoxEntity(
            kind: .mod,
            rawIdentifier: "abc#contentpatcher",
            title: "Content Patcher",
            subtitle: "Content • Version 2.0.0",
            symbolName: "puzzlepiece.extension",
            keywords: ["Pathoschild", "2.0.0"],
            route: .mod(id: "abc#contentpatcher"),
            surfaces: [.spotlight]
        )

        let item = try XCTUnwrap(SeedBoxSpotlightIndex.searchableItems(for: [entity]).first)

        XCTAssertEqual(item.uniqueIdentifier, "seedbox:mod:abc#contentpatcher")
        XCTAssertEqual(item.domainIdentifier, SeedBoxSpotlightIndex.domainIdentifier)
        XCTAssertEqual(item.attributeSet.title, "Content Patcher")
        XCTAssertEqual(item.attributeSet.contentDescription, "Content • Version 2.0.0")
        XCTAssertEqual(item.attributeSet.keywords, ["Pathoschild", "2.0.0"])
    }

    func testNewerRequestSupersedesSnapshotWaitingForDeletion() async {
        let searchIndex = ControlledSearchIndex()
        let indexer = SeedBoxSpotlightIndexer(searchIndex: searchIndex)
        let oldEntity = makeEntity(id: "old", title: "Old")
        let newEntity = makeEntity(id: "new", title: "New")

        indexer.reindex([oldEntity])
        await searchIndex.waitForDeleteCount(1)
        indexer.reindex([newEntity])
        searchIndex.releaseFirstDelete()
        await indexer.waitUntilIdle()

        XCTAssertEqual(searchIndex.deleteCount, 2)
        XCTAssertEqual(searchIndex.indexedEntityIDs, [["seedbox:mod:new"]])
    }

    func testIndexFollowsTheLibraryWithoutAWindow() async throws {
        let install = try makeInstall()
        let modURL = try makeInstalledMod(name: "Content Patcher", in: install)
        let searchIndex = SpySearchIndex()
        let viewModel = makeViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults(),
            searchIndex: searchIndex
        )

        await viewModel.chooseModsFolder(install.modDirectoryURL)
        try await waitUntil { searchIndex.modSubtitles.count == 1 }
        XCTAssertTrue(searchIndex.modSubtitles[0].contains("1.2.3"))
        let indexedVersions = searchIndex.versions.count

        // Turning a mod off changes nothing that Spotlight shows.
        let mod = try XCTUnwrap(viewModel.state.mods.first)
        await viewModel.setMod(mod, enabled: false)
        await viewModel.setMod(mod, enabled: true)

        // An update keeps the mod's folder, and so its identity.
        try writeManifest(name: "Content Patcher", to: modURL, version: "2.0.0")
        await viewModel.refresh()
        try await waitUntil { searchIndex.modSubtitles.first?.contains("2.0.0") == true }
        XCTAssertEqual(searchIndex.versions.count, indexedVersions + 1)
    }

    func testIndexIsEmptiedWithoutFolderAccessButNotBeforeTheModsAreLoaded() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)
        let defaults = try makeIsolatedUserDefaults()
        let searchIndex = SpySearchIndex()
        let viewModel = makeViewModel(for: install, defaults: defaults, searchIndex: searchIndex)
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        try await waitUntil { searchIndex.modSubtitles.count == 1 }

        let indexer = SeedBoxSpotlightIndexer(searchIndex: searchIndex)
        let indexedVersions = searchIndex.versions.count
        var state = viewModel.state
        state.hasLoadedMods = false
        indexer.update(from: state)
        await indexer.waitUntilIdle()
        XCTAssertEqual(searchIndex.versions.count, indexedVersions)

        state.hasSavedFolderAccess = false
        indexer.update(from: state)
        await indexer.waitUntilIdle()
        XCTAssertEqual(searchIndex.versions.last, [])
    }

    func testAFailedUpdateIsTriedAgainWithTheNextState() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)
        let viewModel = await makeReadyViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults()
        )
        let searchIndex = SpySearchIndex()
        let indexer = SeedBoxSpotlightIndexer(searchIndex: searchIndex)

        searchIndex.failsToDelete = true
        indexer.update(from: viewModel.state)
        await indexer.waitUntilIdle()
        XCTAssertTrue(searchIndex.versions.isEmpty)

        searchIndex.failsToDelete = false
        indexer.update(from: viewModel.state)
        await indexer.waitUntilIdle()
        XCTAssertEqual(searchIndex.modSubtitles.count, 1)
    }

    private func makeEntity(id: String, title: String) -> SeedBoxEntity {
        SeedBoxEntity(
            kind: .mod,
            rawIdentifier: id,
            title: title,
            subtitle: nil,
            symbolName: "puzzlepiece.extension",
            keywords: [],
            route: .mod(id: id),
            surfaces: [.spotlight]
        )
    }
}

@MainActor
private final class ControlledSearchIndex: SeedBoxSearchIndexing {
    private(set) var deleteCount = 0
    private(set) var indexedEntityIDs: [[String]] = []
    private var firstDeleteContinuation: CheckedContinuation<Void, Never>?

    func deleteSeedBoxItems() async throws {
        deleteCount += 1
        guard deleteCount == 1 else {
            return
        }

        await withCheckedContinuation { continuation in
            firstDeleteContinuation = continuation
        }
    }

    func index(_ entities: [SeedBoxEntity]) async throws {
        indexedEntityIDs.append(entities.map(\.systemIdentifier))
    }

    func waitForDeleteCount(_ expectedCount: Int) async {
        while deleteCount < expectedCount {
            await Task.yield()
        }
    }

    func releaseFirstDelete() {
        firstDeleteContinuation?.resume()
        firstDeleteContinuation = nil
    }
}
